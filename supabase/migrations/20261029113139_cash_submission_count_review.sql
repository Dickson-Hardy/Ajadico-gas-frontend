begin;
set local lock_timeout='5s';
alter table public.interim_cash_drops
 add column original_amount numeric,
 add column counted_amount numeric,
 add column review_note text,
 add column correction_note text,
 add column needs_correction boolean not null default false,
 add column revision integer not null default 0,
 add column handover_adjustment_pending numeric not null default 0;
update public.interim_cash_drops set original_amount=amount;
alter table public.interim_cash_drops alter column original_amount set not null;
create index cash_review_history_idx on public.responsibility_audit(target_table,target_id,recorded_at);

-- Only counted, audited server actions may change a recorded cash submission.
create function app_private.protect_cash_review() returns trigger language plpgsql set search_path='' as $$
begin
 if current_user not in ('authenticated','anon') then
  if tg_op='INSERT' and new.original_amount is null then new.original_amount:=new.amount; end if;
  return new;
 end if;
 if tg_op='UPDATE' then raise exception 'Use the cash count or attendant correction action'; end if;
 if new.status<>'pending' or new.acknowledged_by is not null or new.acknowledged_at is not null or new.counted_amount is not null or new.needs_correction or new.revision<>0 or new.review_note is not null or new.correction_note is not null or new.handover_adjustment_pending<>0 or (new.original_amount is not null and new.original_amount<>new.amount) then raise exception 'Cash must be submitted pending review'; end if;
 new.original_amount:=new.amount;
 return new;
end $$;
revoke all on function app_private.protect_cash_review() from public,anon,authenticated;
create trigger cash_review_only before insert or update on public.interim_cash_drops for each row execute function app_private.protect_cash_review();

create or replace function app_private.guard_cashier_work() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; station uuid; row_data jsonb:=to_jsonb(new); prior jsonb;
begin
 if coalesce(current_setting('role',true),'none') not in ('authenticated','anon') then return new; end if;
 select * into actor from public.profiles where id=public.authenticated_profile_id();
 if tg_op='UPDATE' then prior:=to_jsonb(old); end if;
 if tg_table_name='remittances' then
  -- Attendants may submit their own handovers. Review fields still require cashier authority.
  if actor.role::text='attendant' and new.attendant_id=actor.id and new.verified_by is null and new.verified_at is null and new.cashier_notes is null then return new; end if;
  select st.id into station from public.shifts sh join public.stations st on st.id::text=sh.station_id::text or st.code=sh.station_id::text where sh.id::text=new.shift_id::text;
 elsif tg_table_name='interim_cash_drops' then
  if actor.role::text='attendant' and new.attendant_id=actor.id and new.status='pending' and new.acknowledged_by is null and new.acknowledged_at is null then return new; end if;
  select id into station from public.stations where id::text=row_data->>'station_id' or code=row_data->>'station_id';
 else
  station:=(row_data->>'station_id')::uuid;
 end if;
 if actor.id is null or not actor.is_active or not public.app_user_can_access_station(station) or
    not (actor.role::text in ('cashier','director') or (actor.role::text='manager' and actor.cashier_enabled)) then
  raise exception 'Cashier access must be enabled by the director' using errcode='42501'; end if;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation)
 values(actor.id,actor.role::text,'cashier',station,tg_table_name,row_data->>'id',tg_op);
 return new;
end $$;
revoke all on function app_private.guard_cashier_work() from public,anon,authenticated;

create function public.app_cash_submissions(p_station_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor public.profiles; rows jsonb;
begin
 actor:=public.app_require_actor(p_station_id,array['attendant','cashier','manager','director']);
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into rows from (
 select d.*,coalesce(nullif(trim(p.full_name),''),nullif(trim(p.display_name),''),'Name unavailable') as attendant_name,
 (select coalesce(jsonb_agg(coalesce(nullif(n.display_name,''),'Pump '||n.nozzle_number::text)||' · '||f.code order by n.nozzle_number),'[]'::jsonb)
 from public.shift_nozzle_assignments a join public.nozzles n on n.id=a.nozzle_id join public.fuel_products f on f.id=n.product_id where a.shift_id=d.shift_id and a.attendant_id=d.attendant_id) as pump_names,
 (select coalesce(jsonb_agg(to_jsonb(h) order by h.recorded_at desc),'[]'::jsonb) from (
  select a.operation,a.details,a.recorded_at,coalesce(nullif(p2.full_name,''),p2.display_name) as actor_name
  from public.responsibility_audit a join public.profiles p2 on p2.id=a.actor_id
  where a.target_table='interim_cash_drops' and a.target_id=d.id::text and a.operation in ('CASH_FLAG','CASH_CORRECT','CASH_ACCEPT') order by a.recorded_at desc limit 30
 ) h) as review_history
 from public.interim_cash_drops d left join public.profiles p on p.id=d.attendant_id
 where d.station_id in (p_station_id::text,(select code from public.stations where id=p_station_id))
 and (actor.role::text<>'attendant' or d.attendant_id=actor.id)
 and (d.status<>'acknowledged' or d.id in (select id from public.interim_cash_drops where station_id=d.station_id and status='acknowledged' order by created_at desc limit 100))
 ) x;
 return rows;
end $$;
revoke all on function public.app_cash_submissions(uuid) from public,anon;
grant execute on function public.app_cash_submissions(uuid) to authenticated;

create function public.app_review_cash_submission(p_id uuid,p_revision integer,p_counted numeric,p_note text default '') returns boolean
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; d public.interim_cash_drops; station uuid; old_amount numeric;
begin
 select * into d from public.interim_cash_drops where id=p_id;
 select id into station from public.stations where id::text=d.station_id or code=d.station_id;
 actor:=public.app_require_actor(station,array['cashier','manager','director']);
 if actor.role::text='manager' and not actor.cashier_enabled then raise exception 'Cashier access must be enabled by the director'; end if;
 perform 1 from public.remittances where shift_id=d.shift_id and attendant_id=d.attendant_id order by id for update;
 select * into d from public.interim_cash_drops where id=p_id for update;
 if d.id is null or d.status<>'pending' or d.revision is distinct from p_revision then raise exception 'This cash submission changed. Refresh before reviewing it'; end if;
 if d.needs_correction then raise exception 'Wait for the attendant to correct and resubmit this cash'; end if;
 if p_counted is null or p_counted<0 or p_counted>=1000000000000 or p_counted::text in ('NaN','Infinity','-Infinity') or round(p_counted,2)<>p_counted then raise exception 'Enter a valid counted cash amount'; end if;
 if length(coalesce(p_note,''))>2000 then raise exception 'Keep the review note within 2000 characters'; end if;
 if p_counted<>d.amount and (p_note is null or length(trim(p_note)) not between 3 and 2000) then raise exception 'Explain the difference before flagging this submission'; end if;
 if p_counted<>d.amount then
  update public.interim_cash_drops set counted_amount=p_counted,review_note=trim(p_note),needs_correction=true,revision=revision+1 where id=d.id;
 else
  if d.handover_adjustment_pending<>0 then
   if exists(select 1 from public.remittances where shift_id=d.shift_id and attendant_id=d.attendant_id and status='verified') then raise exception 'A verified handover cannot be rewritten'; end if;
   if exists(select 1 from public.remittances where shift_id=d.shift_id and attendant_id=d.attendant_id and cash_declared+d.handover_adjustment_pending<0) then raise exception 'The cash correction exceeds the handover declaration'; end if;
   update public.remittances set cash_declared=cash_declared+d.handover_adjustment_pending where shift_id=d.shift_id and attendant_id=d.attendant_id and status<>'verified';
  end if;
  update public.interim_cash_drops set counted_amount=p_counted,review_note=nullif(trim(p_note),''),needs_correction=false,status='acknowledged',acknowledged_by=actor.id,acknowledged_at=now(),revision=revision+1,handover_adjustment_pending=0 where id=d.id;
 end if;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'cashier',station,'interim_cash_drops',d.id::text,case when p_counted=d.amount then 'CASH_ACCEPT' else 'CASH_FLAG' end,
 jsonb_build_object('claimed',d.amount,'counted',p_counted,'difference',p_counted-d.amount,'note',trim(p_note),'revision',d.revision,'handover_adjustment',case when p_counted=d.amount then d.handover_adjustment_pending else 0 end));
 return true;
end $$;
revoke all on function public.app_review_cash_submission(uuid,integer,numeric,text) from public,anon;
grant execute on function public.app_review_cash_submission(uuid,integer,numeric,text) to authenticated;

create function public.app_correct_cash_submission(p_id uuid,p_revision integer,p_amount numeric,p_reason text) returns boolean
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; d public.interim_cash_drops; station uuid;
begin
 select * into d from public.interim_cash_drops where id=p_id;
 select id into station from public.stations where id::text=d.station_id or code=d.station_id;
 actor:=public.app_require_actor(station,array['attendant']);
 perform 1 from public.remittances where shift_id=d.shift_id and attendant_id=d.attendant_id order by id for update;
 select * into d from public.interim_cash_drops where id=p_id for update;
 if d.attendant_id is distinct from actor.id then raise exception 'You can only correct your own cash submission'; end if;
 if d.status<>'pending' or not d.needs_correction or d.revision is distinct from p_revision then raise exception 'This submission is not waiting for your correction. Refresh it'; end if;
 if exists(select 1 from public.remittances where shift_id=d.shift_id and attendant_id=d.attendant_id and status='verified') then raise exception 'A verified handover cannot be corrected here'; end if;
 if p_amount is null or p_amount<0 or p_amount>=1000000000000 or p_amount::text in ('NaN','Infinity','-Infinity') or round(p_amount,2)<>p_amount or p_reason is null or length(trim(p_reason)) not between 3 and 2000 then raise exception 'Enter a valid amount and explain the correction'; end if;
 update public.interim_cash_drops set amount=p_amount,correction_note=trim(p_reason),needs_correction=false,revision=revision+1,
 handover_adjustment_pending=handover_adjustment_pending+case when exists(select 1 from public.remittances where shift_id=d.shift_id and attendant_id=d.attendant_id) then p_amount-d.amount else 0 end where id=d.id;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'attendant',station,'interim_cash_drops',d.id::text,'CASH_CORRECT',
 jsonb_build_object('previous_claim',d.amount,'corrected_claim',p_amount,'cashier_counted',d.counted_amount,'reason',trim(p_reason),'revision',d.revision));
 return true;
end $$;
revoke all on function public.app_correct_cash_submission(uuid,integer,numeric,text) from public,anon;
grant execute on function public.app_correct_cash_submission(uuid,integer,numeric,text) to authenticated;

-- Protect a corrected handover from stale outbox retries of its earlier cash.
create function app_private.protect_corrected_cash_handover() returns trigger language plpgsql set search_path='' as $$
begin
 if current_user in ('authenticated','anon') and new.cash_declared is distinct from old.cash_declared and exists(
  select 1 from public.interim_cash_drops d
  where d.correction_note is not null and d.shift_id=new.shift_id and d.attendant_id=new.attendant_id) then raise exception 'Cash was corrected through review. Refresh the handover instead of overwriting it'; end if;
 return new;
end $$;
revoke all on function app_private.protect_corrected_cash_handover() from public,anon,authenticated;
create trigger corrected_cash_handover before update on public.remittances for each row execute function app_private.protect_corrected_cash_handover();

create or replace function public.app_my_staff_records(p_before timestamptz default null,p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor public.profiles; result jsonb;
begin
 select * into actor from public.profiles where id=public.authenticated_profile_id();
 if actor.id is null or not actor.is_active then raise exception 'Sign in to view your records' using errcode='42501'; end if;
 select jsonb_build_object('profile',jsonb_build_object('id',actor.id,'full_name',actor.full_name,'display_name',actor.display_name,'role',actor.role,'base_salary',actor.base_salary,'station_id',actor.station_id),
 'sales_total',coalesce((select sum(expected_sales_value) from public.remittances where attendant_id=actor.id),0),
 'shifts',(select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc,r.id desc),'[]'::jsonb) from
   (select r.id,r.shift_id,r.expected_sales_value,r.total_declared,r.variance,r.status,r.created_at,
 r.cash_declared,r.pos_card_declared,r.pos_transfer_declared,r.bank_transfer_declared,r.credit_sales_declared,r.approved_pump_expenses,r.approved_non_sale_fuel,
 (select coalesce(jsonb_agg(jsonb_build_object('name',n.display_name,'opening',a.opening_reading,'closing',a.closing_reading,'litres',a.litres_sold,'meter_value',a.expected_sales_value) order by n.nozzle_number),'[]'::jsonb)
 from public.shift_nozzle_assignments a join public.nozzles n on n.id=a.nozzle_id where a.shift_id::text=r.shift_id::text and a.attendant_id=actor.id) as pumps
 from public.remittances r where r.attendant_id=actor.id and (p_before is null or (created_at,id)<(p_before,p_before_id)) order by created_at desc,id desc limit 50) r),
 'adjustments',(select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at desc),'[]'::jsonb) from
   (select id,amount,adjustment_type,status,decision_notes,created_at from public.attendant_salary_adjustments where attendant_id=actor.id order by created_at desc,id limit 100) a),
 'payroll',(select coalesce(jsonb_agg(to_jsonb(p) order by p.created_at desc),'[]'::jsonb) from
   (select month_year,base_salary,total_shortages_deducted,total_excesses_credited,net_payable,carried_deficit,status,settled_at,created_at from public.attendant_shortages where attendant_id=actor.id::text order by created_at desc limit 24) p)) into result;
 return result || jsonb_build_object('cash_submissions',case when actor.station_id is null then '[]'::jsonb else (select coalesce(jsonb_agg(value),'[]'::jsonb) from jsonb_array_elements(public.app_cash_submissions(actor.station_id)) where value->>'attendant_id'=actor.id::text) end);
end $$;
revoke all on function public.app_my_staff_records(timestamptz,uuid) from public,anon;
grant execute on function public.app_my_staff_records(timestamptz,uuid) to authenticated;


commit;
