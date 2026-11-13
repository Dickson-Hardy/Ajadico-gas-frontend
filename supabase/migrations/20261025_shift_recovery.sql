begin;
-- The legacy bootstrap converted nozzle UUIDs to integers. Preserve that
-- historical column and recover UUIDs only where branch/number is unambiguous.
do $$ declare kind text; c record; begin
  select data_type into kind from information_schema.columns where table_schema='public' and table_name='shift_nozzle_assignments' and column_name='nozzle_id';
  if kind<>'uuid' then
    alter table public.shift_nozzle_assignments add column nozzle_uuid uuid;
    update public.shift_nozzle_assignments a set nozzle_uuid=n.id
      from public.shifts s join public.stations st on (s.station_id::text=st.id::text or s.station_id::text=st.code)
      join public.nozzles n on n.station_id=st.id
      where a.shift_id::text=s.id::text and n.nozzle_number::text=a.nozzle_id::text;
    if exists(select 1 from public.shift_nozzle_assignments where nozzle_uuid is null) then
      raise exception 'Resolve historical meter rows with missing or ambiguous pump UUIDs before this migration';
    end if;
    for c in select conname from pg_constraint where conrelid='public.shift_nozzle_assignments'::regclass and contype='u'
      and pg_get_constraintdef(oid)='UNIQUE (shift_id, nozzle_id)' loop
      execute format('alter table public.shift_nozzle_assignments drop constraint %I',c.conname);
    end loop;
    alter table public.shift_nozzle_assignments rename column nozzle_id to legacy_nozzle_number;
    alter table public.shift_nozzle_assignments rename column nozzle_uuid to nozzle_id;
    alter table public.shift_nozzle_assignments alter column nozzle_id set not null;
    alter table public.shift_nozzle_assignments add foreign key(nozzle_id) references public.nozzles(id);
  end if;
end $$;
create unique index if not exists shift_pump_identity_unique on public.shift_nozzle_assignments(shift_id,nozzle_id);
-- Each attendant has an independent shift identity; sharing a branch/time slot
-- must not cause another attendant's session insert to be treated as a retry.
do $$ declare c record; begin
  for c in select conname from pg_constraint where conrelid='public.shifts'::regclass and contype='u'
    and pg_get_constraintdef(oid)='UNIQUE (station_id, business_date, shift_type)' loop
    execute format('alter table public.shifts drop constraint %I',c.conname);
  end loop;
end $$;
create unique index if not exists shifts_staff_business_slot on public.shifts(station_id,business_date,shift_type,opened_by);
alter table public.shift_nozzle_assignments add column if not exists carried_litres numeric(14,3) not null default 0;
alter table public.shift_nozzle_assignments add column if not exists carried_sales_value numeric(14,2) not null default 0;
alter table public.shift_nozzle_assignments alter column litres_sold set expression as (
  carried_litres+case when closing_reading>=opening_reading then closing_reading-opening_reading else 0 end);
alter table public.shift_nozzle_assignments alter column expected_sales_value set expression as (
  carried_sales_value+case when closing_reading>=opening_reading then (closing_reading-opening_reading)*price_per_litre else 0 end);

-- Amendments apply only the difference from the previous meter snapshot.
create or replace function public.apply_shift_metered_stock()
returns trigger language plpgsql security definer set search_path='' as $$
declare station_ref text; before_snapshot jsonb:='[]'; movement record;
begin
  select station_id::text into station_ref from public.shifts where id::text=new.shift_id::text;
  if TG_OP='UPDATE' then before_snapshot:=old.metered_stock; end if;
  if jsonb_typeof(new.metered_stock)<>'array' then raise exception 'Invalid meter snapshot'; end if;
  if exists(select 1 from jsonb_array_elements(new.metered_stock) e where
    (e->>'litres')::numeric is null or (e->>'litres')::numeric<0 or
    (e->>'litres')::numeric>100000000 or (e->>'litres')::numeric::text in ('NaN','Infinity','-Infinity'))
    then raise exception 'Invalid metered volume'; end if;
  for movement in select code,sum(volume) as delta from (
    select e->>'tank_code' as code,(e->>'litres')::numeric as volume from jsonb_array_elements(new.metered_stock) e
    union all select e->>'tank_code',-(e->>'litres')::numeric from jsonb_array_elements(before_snapshot) e
  ) changes group by code loop
    update public.tanks t set calculated_stock_litres=coalesce(t.calculated_stock_litres,0)-movement.delta
      from public.stations s where (s.id::text=station_ref or s.code=station_ref)
        and t.station_id=s.id and t.code=movement.code;
    if not found then raise exception 'Meter snapshot tank not found'; end if;
  end loop;
  return new;
end $$;
drop trigger if exists remittance_metered_stock on public.remittances;
create trigger remittance_metered_stock after insert or update of metered_stock on public.remittances
for each row execute function public.apply_shift_metered_stock();
drop trigger if exists remittance_adjustment_snapshot on public.remittances;
create trigger remittance_adjustment_snapshot before insert or update of approved_pump_expenses,approved_non_sale_fuel,metered_stock on public.remittances
for each row execute function public.validate_shift_adjustment_snapshot();

create or replace function public.app_open_or_resume_shift(p_id uuid,p_station_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor public.profiles; station public.stations; entry public.shifts; pumps jsonb;
  slot public.shift_type:=case when extract(hour from now() at time zone 'Africa/Lagos')<14 then 'morning'::public.shift_type else 'afternoon_evening'::public.shift_type end;
begin
  actor:=public.app_require_actor(p_station_id,array['attendant']);
  select * into station from public.stations where id=p_station_id and is_active;
  if station.id is null then raise exception 'Active station required'; end if;
  -- Resume an unfinished shift even when it crosses the normal time boundary.
  select * into entry from public.shifts where opened_by=actor.id and station_id::text in (station.id::text,station.code)
    and status::text in ('open','closing_pending') order by opened_at desc limit 1 for update;
  if entry.id is null then
    insert into public.shifts(id,station_id,business_date,shift_type,status,opened_by)
      values(p_id,station.code,(now() at time zone 'Africa/Lagos')::date,slot,'open',actor.id)
      on conflict(station_id,business_date,shift_type,opened_by) do update set opened_by=excluded.opened_by
      returning * into entry;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'displayName',n.display_name,'nozzleNumber',n.nozzle_number,
    'productName',f.code,'tankCode',t.code,'openingReading',coalesce(a.opening_reading,n.latest_meter_reading),
    'closingReading',a.closing_reading,'pricePerLitre',coalesce(a.price_per_litre,
      (select price_per_litre from public.fuel_prices where station_id=station.id and product_id=n.product_id and effective_from<=entry.opened_at order by effective_from desc limit 1),0),
    'isOpeningConfirmed',coalesce(a.is_opening_confirmed,false),'carriedLitres',coalesce(a.carried_litres,0),
    'carriedSalesValue',coalesce(a.carried_sales_value,0))),'[]'::jsonb) into pumps
    from public.nozzles n join public.fuel_products f on f.id=n.product_id join public.tanks t on t.id=n.supplying_tank_id
    left join public.shift_nozzle_assignments a on a.nozzle_id=n.id and a.shift_id::text=entry.id::text
    where n.station_id=station.id and n.is_active;
  return jsonb_build_object('shift',to_jsonb(entry),'pumps',pumps);
end $$;
revoke all on function public.app_open_or_resume_shift(uuid,uuid) from public,anon;
grant execute on function public.app_open_or_resume_shift(uuid,uuid) to authenticated;

-- Direct REST requests must obey the same ownership and review boundaries as
-- the UI. Trusted transaction RPCs run as their owner and validate actors first.
create or replace function public.app_guard_business_write()
returns trigger language plpgsql set search_path='' as $$
declare actor public.profiles;
begin
  if current_user not in ('anon','authenticated') then return new; end if;
  actor:=public.app_current_profile();
  if actor.id is null then raise exception 'Verified staff required' using errcode='42501'; end if;
  if TG_TABLE_NAME='remittances' then
    if actor.role::text='attendant' then
      if new.attendant_id<>actor.id or new.status::text<>'submitted' or
        not exists(select 1 from public.shifts where id::text=new.shift_id::text and opened_by=actor.id) or
        (TG_OP='UPDATE' and old.status::text<>'submitted') then
        raise exception 'Attendants may only submit their own unverified handover' using errcode='42501';
      end if;
    elsif TG_OP='INSERT' or (to_jsonb(new)-array['status','cashier_notes','verified_by','verified_at','total_declared','variance']) is distinct from
        (to_jsonb(old)-array['status','cashier_notes','verified_by','verified_at','total_declared','variance']) then
      raise exception 'Reviewers cannot rewrite attendant declarations' using errcode='42501';
    end if;
  elsif TG_TABLE_NAME='nozzles' and actor.role::text='attendant' then
    if TG_OP='INSERT' or (to_jsonb(new)-'latest_meter_reading') is distinct from (to_jsonb(old)-'latest_meter_reading') or
      new.latest_meter_reading<old.latest_meter_reading then raise exception 'Attendants may only advance pump meters' using errcode='42501'; end if;
  elsif TG_TABLE_NAME='shifts' and actor.role::text='attendant' then
    if new.opened_by<>actor.id or new.status::text='verified' or
      (TG_OP='UPDATE' and (old.opened_by<>actor.id or new.station_id is distinct from old.station_id)) then
      raise exception 'Shift ownership mismatch' using errcode='42501'; end if;
  elsif TG_TABLE_NAME='shift_nozzle_assignments' then
    if new.attendant_id<>actor.id or not exists(select 1 from public.nozzles where id=new.nozzle_id and station_id=actor.station_id) or not exists(select 1 from public.shifts where id::text=new.shift_id::text and opened_by=actor.id)
      then raise exception 'Meter assignment ownership mismatch' using errcode='42501'; end if;
  elsif TG_TABLE_NAME='attendant_salary_adjustments' and actor.role::text<>'director' then
    if new.status::text<>'Pending Review' or (TG_OP='UPDATE' and old.status::text<>'Pending Review')
      then raise exception 'Director approval required for payroll deductions' using errcode='42501'; end if;
  elsif TG_TABLE_NAME in ('interim_cash_drops','shift_pos_transactions') then
    if actor.role::text='attendant' then
      if new.attendant_id<>actor.id or not exists(select 1 from public.shifts where id::text=new.shift_id::text and opened_by=actor.id) then
        raise exception 'Collection ownership mismatch' using errcode='42501'; end if;
      if TG_TABLE_NAME='interim_cash_drops' and to_jsonb(new)->>'status'<>'pending' then
        raise exception 'Cashiers acknowledge cash custody' using errcode='42501'; end if;
    elsif TG_OP='INSERT' or (to_jsonb(new)-array['status','acknowledged_by','acknowledged_at']) is distinct from
      (to_jsonb(old)-array['status','acknowledged_by','acknowledged_at']) then
      raise exception 'Reviewers cannot rewrite collection amounts' using errcode='42501';
    end if;
  elsif TG_TABLE_NAME='bank_deposits' and actor.role::text<>'director' then
    if new.status not in ('awaiting_bank','pending') then
      raise exception 'Director bank confirmation required' using errcode='42501'; end if;
  end if;
  return new;
end $$;
revoke all on function public.app_guard_business_write() from public,anon,authenticated;
do $$ declare tab text; begin
  foreach tab in array array['remittances','nozzles','shifts','shift_nozzle_assignments','attendant_salary_adjustments','interim_cash_drops','shift_pos_transactions','bank_deposits'] loop
    execute format('drop trigger if exists verified_business_write on public.%I',tab);
    execute format('create trigger verified_business_write before insert or update on public.%I for each row execute function public.app_guard_business_write()',tab);
  end loop;
end $$;

create or replace function public.app_remittance_shift_status()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  update public.shifts set status=case when new.status::text='verified' then 'verified'::public.shift_status else 'closing_pending'::public.shift_status end
    where id::text=new.shift_id::text;
  return new;
end $$;
revoke all on function public.app_remittance_shift_status() from public,anon,authenticated;
drop trigger if exists remittance_shift_status on public.remittances;
create trigger remittance_shift_status after insert or update of status on public.remittances
for each row execute function public.app_remittance_shift_status();
notify pgrst,'reload schema';
commit;
