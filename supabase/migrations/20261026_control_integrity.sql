-- Atomic changeover and server-enforced final review gates.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';
create or replace function public.app_record_tank_changeover(p_entry jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare branch public.stations; actor public.profiles;
  source public.tanks; target public.tanks; pump public.nozzles;
  prior public.tank_changeovers; entry_id uuid := (p_entry->>'id')::uuid;
  meters jsonb := p_entry->'switch_readings'; pair record; cutoff numeric;
  before_dip numeric := (p_entry->>'from_tank_dip_litres')::numeric;
  after_dip numeric := (p_entry->>'to_tank_dip_litres')::numeric;
begin
  select * into branch from public.stations where code=p_entry->>'station_code' for update;
  if branch.id is null then raise exception 'Station unavailable'; end if;
  actor := public.app_require_actor(branch.id,array['manager','director']);
  select * into prior from public.tank_changeovers where id=entry_id;
  if found then
    if prior.station_id<>branch.id or prior.switched_by is distinct from actor.id or
       prior.product_code is distinct from p_entry->>'product_code' or
       prior.from_tank_code is distinct from p_entry->>'from_tank_code' or
       prior.to_tank_code is distinct from p_entry->>'to_tank_code' or
       prior.switch_readings is distinct from meters or
       prior.from_tank_dip_litres is distinct from before_dip or
       prior.to_tank_dip_litres is distinct from after_dip or
       prior.notes is distinct from p_entry->>'notes' then
      raise exception 'Changeover identity conflict';
    end if;
    return entry_id;
  end if;
  select * into source from public.tanks where station_id=branch.id and code=p_entry->>'from_tank_code' for update;
  select * into target from public.tanks where station_id=branch.id and code=p_entry->>'to_tank_code' for update;
  if branch.has_interlocked_tanks is distinct from true or source.id is null or target.id is null or source.id=target.id or
     source.is_active is distinct from true or target.is_active is distinct from true or
     source.is_interlocked is distinct from true or target.is_interlocked is distinct from true or
     source.product_id<>target.product_id or not exists(select 1 from public.fuel_products where id=source.product_id and code=p_entry->>'product_code') or
     before_dip is null or after_dip is null or before_dip<0 or after_dip<0 or
     before_dip::text in ('NaN','Infinity','-Infinity') or after_dip::text in ('NaN','Infinity','-Infinity') or
     before_dip>source.capacity_litres or after_dip>target.capacity_litres or
     jsonb_typeof(meters) is distinct from 'object' or meters='{}'::jsonb or
     length(coalesce(p_entry->>'notes',''))>2000 then raise exception 'Invalid changeover'; end if;
  -- Lock and validate every pump before any audit, measurement or routing write.
  for pair in select * from jsonb_each_text(meters) order by key loop
    cutoff := pair.value::numeric;
    select * into pump from public.nozzles where id=pair.key::uuid for update;
    if pump.id is null or pump.station_id<>branch.id or not pump.is_active or
       pump.supplying_tank_id is distinct from source.id or pump.product_id is distinct from source.product_id or
       cutoff is null or cutoff::text in ('NaN','Infinity','-Infinity') or cutoff<0 or
       cutoff<coalesce(pump.latest_meter_reading,0) then raise exception 'Invalid transition pump or meter'; end if;
  end loop;
  if exists(select 1 from public.nozzles n where n.station_id=branch.id and n.is_active
      and n.supplying_tank_id=source.id and not (meters ? n.id::text)) then
    raise exception 'Record every affected pump';
  end if;
  insert into public.tank_changeovers(id,station_id,product_code,from_tank_code,to_tank_code,switch_readings,
      from_tank_dip_litres,to_tank_dip_litres,notes,switched_by)
    values(entry_id,branch.id,p_entry->>'product_code',source.code,target.code,meters,
      before_dip,after_dip,p_entry->>'notes',actor.id);
  update public.nozzles set supplying_tank_id=target.id,
      latest_meter_reading=(meters->>id::text)::numeric where meters ? id::text;
  update public.tanks set current_dip_litres=case when id=source.id then before_dip else after_dip end
    where id in (source.id,target.id);
  return entry_id;
end $$;
revoke all on function public.app_record_tank_changeover(jsonb) from public,anon;
grant execute on function public.app_record_tank_changeover(jsonb) to authenticated;
-- Force routing changes through the atomic operation (ordinary director setup
-- still permits single-pump re-piping; it does not create a changeover audit).
revoke insert,update on public.tank_changeovers from authenticated;

create or replace function public.app_validate_remittance_review()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.status::text='verified' and (TG_OP='INSERT' or old.status::text is distinct from 'verified') then
    if exists(select 1 from public.interim_cash_drops where shift_id::text=new.shift_id::text
        and attendant_id=new.attendant_id and status is distinct from 'acknowledged') then
      raise exception 'Acknowledge pending shift cash submissions first';
    end if;
    if (new.pos_card_declared>0 or new.pos_transfer_declared>0 or new.bank_transfer_declared>0)
       and not exists(select 1 from public.remittance_evidence where remittance_id=new.id
         and nullif(btrim(storage_path),'') is not null) then raise exception 'Payment evidence required'; end if;
    if exists(select 1 from public.shift_adjustments where shift_id::text=new.shift_id::text
        and attendant_id::text=new.attendant_id::text and status='pending') then raise exception 'Resolve pending shift adjustments first'; end if;
    if abs((coalesce(new.cash_declared,0)+coalesce(new.pos_card_declared,0)+coalesce(new.pos_transfer_declared,0)+
        coalesce(new.bank_transfer_declared,0)+coalesce(new.credit_sales_declared,0)+coalesce(new.approved_pump_expenses,0))-
        coalesce(new.expected_sales_value,0))>=1 and nullif(btrim(new.cashier_notes),'') is null then
      raise exception 'Explain the shift difference';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.app_validate_remittance_review() from public,anon,authenticated;
drop trigger if exists remittance_review_gates on public.remittances;
create trigger remittance_review_gates before insert or update on public.remittances
  for each row execute function public.app_validate_remittance_review();
-- Draft cleanup uses the Storage API, never deletes object metadata directly.
-- Existing retained evidence is protected even from a stale draft picker.
create or replace function public.app_evidence_unreferenced(p_path text)
returns boolean language sql stable security definer set search_path='' as $$
  select not exists(select 1 from public.remittance_evidence r where strpos(to_jsonb(r)::text,p_path)>0)
    and not exists(select 1 from public.shift_adjustments r where strpos(to_jsonb(r)::text,p_path)>0)
    and not exists(select 1 from public.credit_sales r where strpos(to_jsonb(r)::text,p_path)>0)
    and not exists(select 1 from public.branch_expenses r where strpos(to_jsonb(r)::text,p_path)>0)
    and not exists(select 1 from public.bank_deposits r where strpos(to_jsonb(r)::text,p_path)>0)
    and not exists(select 1 from public.tank_deliveries r where strpos(to_jsonb(r)::text,p_path)>0)
$$;
revoke all on function public.app_evidence_unreferenced(text) from public,anon;
grant execute on function public.app_evidence_unreferenced(text) to authenticated;
create or replace function public.app_can_discard_evidence(p_bucket text,p_path text)
returns boolean language sql stable security definer set search_path='' as $$
  select p_bucket=any(array['remittance-evidence','delivery-waybills','expense-receipts','bank-teller-slips','calibration-evidence','credit-requisitions'])
    and public.app_storage_branch_matches(split_part(p_path,'/',1))
    and split_part(p_path,'/',2)=public.authenticated_profile_id()::text
    and public.app_evidence_unreferenced(p_path)
$$;
revoke all on function public.app_can_discard_evidence(text,text) from public,anon;
grant execute on function public.app_can_discard_evidence(text,text) to authenticated;
grant delete on storage.objects to authenticated;
drop policy if exists retained_evidence_delete_guard on storage.objects;
create policy retained_evidence_delete_guard on storage.objects as restrictive for delete to public
using(bucket_id not in ('remittance-evidence','delivery-waybills','expense-receipts','bank-teller-slips','calibration-evidence','credit-requisitions')
  or ((storage.foldername(name))[2]=public.authenticated_profile_id()::text and public.app_evidence_unreferenced(name)));
create or replace function public.app_tablet_service_status()
returns boolean language sql stable security definer set search_path='' as $$
  select to_regprocedure('public.app_verify_tablet_pin(uuid,text,text)') is not null
    and to_regprocedure('public.app_link_tablet_identity(uuid,uuid)') is not null
$$;
revoke all on function public.app_tablet_service_status() from public,anon,authenticated;
grant execute on function public.app_tablet_service_status() to service_role;
create or replace function public.company_onboarding_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare actor public.profiles;
begin
  select * into actor from public.profiles where id=(select public.authenticated_profile_id());
  if actor.id is null or actor.role::text<>'director' then raise exception 'Verified director required'; end if;
  return jsonb_build_object(
    'workspace',(select to_jsonb(w) from public.company_workspace w where id='company'),
    'policy_configured',exists(select 1 from public.operational_policy where id='company'),
    'active_stations',(select count(*) from public.stations where is_active),
    'unlinked_management',(select count(*) from public.profiles where is_active
       and role::text in ('manager','director') and auth_user_id is null),
    'active_staff',(select count(*) from public.profiles where is_active and role::text<>'director'),
    'unlinked_staff',(select count(*) from public.profiles where is_active and role::text<>'director' and auth_user_id is null),
    'infrastructure_configured',
      exists(select 1 from public.stations where is_active) and not exists(
        select 1 from public.stations s where s.is_active and (
          not exists(select 1 from public.tanks t where t.station_id=s.id and t.is_active and t.capacity_litres>0) or
          not exists(select 1 from public.nozzles n join public.pumps p on p.id=n.pump_id
            where p.station_id=s.id and p.is_active and n.is_active) or
          exists(select 1 from public.nozzles n join public.pumps p on p.id=n.pump_id
            left join public.tanks t on t.id=n.supplying_tank_id
            where p.station_id=s.id and p.is_active and n.is_active and
              (t.id is null or not t.is_active or t.station_id<>s.id or t.product_id<>n.product_id or
               n.latest_meter_reading is null or n.latest_meter_reading<0 or
               not exists(select 1 from public.fuel_prices f where f.station_id=s.id
                 and f.product_id=n.product_id and f.effective_from<=now()
                 and (f.effective_to is null or f.effective_to>now()) and f.price_per_litre>0)))
        )),
    -- Database capability only; the app also checks the deployed Edge endpoint.
    'tablet_authentication_available',public.app_tablet_service_status());
end;
$$;
notify pgrst,'reload schema';
commit;
