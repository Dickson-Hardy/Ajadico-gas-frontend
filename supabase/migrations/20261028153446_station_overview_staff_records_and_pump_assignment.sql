begin;
-- Explicit per-shift responsibility replaces implicit access to every station pump.
create index if not exists remittances_attendant_history_idx on public.remittances(attendant_id,created_at desc,id desc);
create index if not exists salary_adjustments_staff_history_idx on public.attendant_salary_adjustments(attendant_id,created_at desc,id desc);
create index if not exists shortages_staff_history_idx on public.attendant_shortages(attendant_id,created_at desc);
create index if not exists shifts_staff_status_idx on public.shifts(opened_by,status);
alter table public.shift_nozzle_assignments add column assigned_by uuid references public.profiles(id), add column assigned_at timestamptz;
create index shift_assignment_manager_idx on public.shift_nozzle_assignments(assigned_by);
create table public.shift_pump_allocations (
 id uuid primary key default gen_random_uuid(), station_id uuid not null references public.stations(id),
 shift_id uuid not null references public.shifts(id), nozzle_id uuid not null references public.nozzles(id),
 attendant_id uuid not null references public.profiles(id), business_date date not null,
 shift_type public.shift_type not null, assigned_by uuid references public.profiles(id),
 assignment_origin text not null default 'manager' check(assignment_origin in ('manager','legacy_in_progress')),
 assigned_at timestamptz not null default now(), released_at timestamptz
);
create unique index pump_allocations_active_slot_idx on public.shift_pump_allocations(nozzle_id,business_date,shift_type) where released_at is null;
create index pump_allocations_shift_idx on public.shift_pump_allocations(shift_id);
create index pump_allocations_staff_idx on public.shift_pump_allocations(attendant_id,business_date);
create index pump_allocations_manager_idx on public.shift_pump_allocations(assigned_by);
create index pump_allocations_station_idx on public.shift_pump_allocations(station_id,business_date);
alter table public.shift_pump_allocations enable row level security;
revoke all on public.shift_pump_allocations from public,anon,authenticated;
grant select on public.shift_pump_allocations to authenticated;
create policy allocations_read on public.shift_pump_allocations for select to authenticated using (
 public.app_user_can_access_station(station_id) and (attendant_id=(select public.authenticated_profile_id()) or
 (public.app_current_profile()).role::text in ('manager','director')));
-- Preserve only actual historical in-progress meter rows, never infer all station pumps.
-- If historical double allocations exist, the manager must resolve them before rollout.
insert into public.shift_pump_allocations(station_id,shift_id,nozzle_id,attendant_id,business_date,shift_type,assignment_origin)
 select n.station_id,s.id,a.nozzle_id,a.attendant_id,s.business_date,s.shift_type,'legacy_in_progress'
 from public.shift_nozzle_assignments a join public.shifts s on s.id::text=a.shift_id::text join public.nozzles n on n.id=a.nozzle_id
 where s.status::text='open' and a.attendant_id=s.opened_by;

-- Empty auto-created login sessions carry no trading history and become waiting plans.
update public.shifts s set status='assigned',opened_at=null where status::text='open'
 and not exists(select 1 from public.shift_nozzle_assignments where shift_id::text=s.id::text)
 and not exists(select 1 from public.remittances where shift_id::text=s.id::text)
 and not exists(select 1 from public.credit_sales where shift_id::text=s.id::text)
 and not exists(select 1 from public.interim_cash_drops where shift_id::text=s.id::text)
 and not exists(select 1 from public.shift_pos_transactions where shift_id::text=s.id::text)
 and not exists(select 1 from public.shift_adjustments where shift_id::text=s.id::text);

create or replace function public.app_assign_shift_pumps(p_station_id uuid,p_attendant_id uuid,p_pump_ids uuid[],p_business_date date,p_shift_type public.shift_type)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor public.profiles; staff public.profiles; station public.stations; entry public.shifts;
 pump public.nozzles; v_pump_id uuid; old_pumps jsonb;
begin
 actor:=public.app_require_actor(p_station_id,array['manager','director']);
 select * into staff from public.profiles where id=p_attendant_id and station_id=p_station_id and is_active and role::text='attendant' for update;
 select * into station from public.stations where id=p_station_id and is_active;
 if staff.id is null or station.id is null then raise exception 'Choose an active attendant at this station'; end if;
 if p_business_date is null or p_business_date<(now() at time zone 'Africa/Lagos')::date or p_business_date>(now() at time zone 'Africa/Lagos')::date+7 or p_shift_type is null or
 coalesce(cardinality(p_pump_ids),0)=0 or cardinality(p_pump_ids)<>(select count(distinct x) from unnest(p_pump_ids) x) then raise exception 'Choose one or more pumps and a valid shift'; end if;
 perform 1 from public.nozzles where id=any(p_pump_ids) and station_id=p_station_id order by id for update;
 if (select count(*) from public.nozzles where id=any(p_pump_ids) and station_id=station.id and is_active)<>cardinality(p_pump_ids) then raise exception 'Every pump must be active at this station'; end if;
 select * into entry from public.shifts where station_id::text in (station.id::text,station.code) and opened_by=staff.id and business_date=p_business_date and shift_type=p_shift_type for update;
 if entry.id is not null and entry.status::text not in ('assigned','cancelled') then raise exception 'This shift has already started. Its assignment is locked'; end if;
 if exists(select 1 from public.shift_pump_allocations a join public.shifts s on s.id=a.shift_id where a.nozzle_id=any(p_pump_ids) and a.released_at is null and a.attendant_id<>staff.id and
 ((a.business_date=p_business_date and a.shift_type=p_shift_type) or (s.status::text='open' and p_business_date=(now() at time zone 'Africa/Lagos')::date and p_shift_type=(case when extract(hour from now() at time zone 'Africa/Lagos')<14 then 'morning' else 'afternoon_evening' end)::public.shift_type))) then raise exception 'A selected pump belongs to another attendant or an unfinished shift'; end if;
 if entry.id is null then
  insert into public.shifts(station_id,business_date,shift_type,status,opened_by,opened_at)
  values(station.code,p_business_date,p_shift_type,'assigned',staff.id,null) returning * into entry;
 end if;
 update public.shifts set status='assigned',opened_at=null where id=entry.id;
 select coalesce(jsonb_agg(nozzle_id),'[]'::jsonb) into old_pumps from public.shift_pump_allocations where shift_id=entry.id;
 delete from public.shift_pump_allocations where shift_id=entry.id;
 delete from public.shift_nozzle_assignments where shift_id::text=entry.id::text;
 foreach v_pump_id in array p_pump_ids loop
  select * into pump from public.nozzles where id=v_pump_id;
  insert into public.shift_pump_allocations(station_id,shift_id,nozzle_id,attendant_id,business_date,shift_type,assigned_by)
  values(station.id,entry.id,pump.id,staff.id,p_business_date,p_shift_type,actor.id);
  insert into public.shift_nozzle_assignments(shift_id,nozzle_id,attendant_id,opening_reading,price_per_litre,is_opening_confirmed,assigned_by,assigned_at)
  values(entry.id::text,pump.id,staff.id,pump.latest_meter_reading,0,false,actor.id,now());
 end loop;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'management',station.id,'shift_pump_allocations',entry.id::text,'ASSIGN',jsonb_build_object('attendant_id',staff.id,'previous_pumps',old_pumps,'pumps',to_jsonb(p_pump_ids)));
 return entry.id;
end $$;
revoke all on function public.app_assign_shift_pumps(uuid,uuid,uuid[],date,public.shift_type) from public,anon;
grant execute on function public.app_assign_shift_pumps(uuid,uuid,uuid[],date,public.shift_type) to authenticated;

create or replace function public.app_cancel_shift_assignment(p_shift_id uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare entry public.shifts; actor public.profiles; station uuid; prior_pumps jsonb;
begin
 select * into entry from public.shifts where id=p_shift_id;
 select id into station from public.stations where id::text=entry.station_id::text or code=entry.station_id::text;
 actor:=public.app_require_actor(station,array['manager','director']);
 perform 1 from public.profiles where id=entry.opened_by for update;
 perform 1 from public.nozzles n join public.shift_pump_allocations a on a.nozzle_id=n.id where a.shift_id=entry.id order by n.id for update of n;
 select * into entry from public.shifts where id=p_shift_id for update;
 if entry.status::text<>'assigned' then raise exception 'Only an unstarted assignment can be removed'; end if;
 select coalesce(jsonb_agg(nozzle_id),'[]'::jsonb) into prior_pumps from public.shift_pump_allocations where shift_id=entry.id;
 delete from public.shift_pump_allocations where shift_id=entry.id;
 delete from public.shift_nozzle_assignments where shift_id::text=entry.id::text;
 update public.shifts set status='cancelled' where id=entry.id;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'management',station,'shift_pump_allocations',entry.id::text,'CANCEL',jsonb_build_object('attendant_id',entry.opened_by,'pumps',prior_pumps));
 return true;
end $$;
revoke all on function public.app_cancel_shift_assignment(uuid) from public,anon;
grant execute on function public.app_cancel_shift_assignment(uuid) to authenticated;

create or replace function public.app_open_or_resume_shift(p_id uuid,p_station_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; station public.stations; entry public.shifts; pumps jsonb;
 slot public.shift_type:=case when extract(hour from now() at time zone 'Africa/Lagos')<14 then 'morning'::public.shift_type else 'afternoon_evening'::public.shift_type end;
begin
 actor:=public.app_require_actor(p_station_id,array['attendant']);
 select * into station from public.stations where id=p_station_id and is_active;
 if station.id is null then raise exception 'Active station required'; end if;
 -- Serialize starts with assignment edits and keep one active shift per person.
 perform 1 from public.profiles where id=actor.id for update;
 select * into entry from public.shifts where opened_by=actor.id and station_id::text in (station.id::text,station.code) and status::text='open' order by opened_at desc limit 1 for update;
 if entry.id is null then
  select * into entry from public.shifts where opened_by=actor.id and station_id::text in (station.id::text,station.code) and status::text='assigned'
   and business_date=(now() at time zone 'Africa/Lagos')::date and shift_type=slot for update;
  if entry.id is null then return jsonb_build_object('shift',null,'pumps','[]'::jsonb,'waiting_for_assignment',true); end if;
  perform 1 from public.nozzles n join public.shift_pump_allocations a on a.nozzle_id=n.id where a.shift_id=entry.id order by n.id for update of n;
  if exists(select 1 from public.shift_pump_allocations mine join public.shift_pump_allocations other on other.nozzle_id=mine.nozzle_id and other.shift_id<>mine.shift_id
    join public.shifts s on s.id=other.shift_id where mine.shift_id=entry.id and s.status::text='open') then return jsonb_build_object('shift',null,'pumps','[]'::jsonb,'waiting_reason','previous_handover'); end if;
  if not exists(select 1 from public.shift_pump_allocations where shift_id=entry.id) then return jsonb_build_object('shift',null,'pumps','[]'::jsonb,'waiting_for_assignment',true); end if;
  if exists(select 1 from public.shift_pump_allocations a join public.nozzles n on n.id=a.nozzle_id where a.shift_id=entry.id and (not n.is_active or n.station_id<>station.id or
     not exists(select 1 from public.fuel_prices f where f.station_id=station.id and f.product_id=n.product_id and f.effective_from<=now() and (f.effective_to is null or f.effective_to>now()) and f.price_per_litre>0))) then return jsonb_build_object('shift',null,'pumps','[]'::jsonb,'waiting_reason','pump_or_price_setup'); end if;
  update public.shifts set status='open',opened_at=now() where id=entry.id returning * into entry;
  update public.shift_nozzle_assignments a set opening_reading=n.latest_meter_reading,
    price_per_litre=(select f.price_per_litre from public.fuel_prices f where f.station_id=station.id and f.product_id=n.product_id and f.effective_from<=entry.opened_at and (f.effective_to is null or f.effective_to>entry.opened_at) order by f.effective_from desc limit 1)
   from public.nozzles n where a.shift_id::text=entry.id::text and a.nozzle_id=n.id;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'displayName',n.display_name,'nozzleNumber',n.nozzle_number,'productName',f.code,'tankCode',t.code,
 'openingReading',a.opening_reading,'closingReading',a.closing_reading,'pricePerLitre',a.price_per_litre,'isOpeningConfirmed',coalesce(a.is_opening_confirmed,false),
 'carriedLitres',a.carried_litres,'carriedSalesValue',a.carried_sales_value)),'[]'::jsonb) into pumps
 from public.shift_nozzle_assignments a join public.shift_pump_allocations allocation on allocation.shift_id=entry.id and allocation.nozzle_id=a.nozzle_id and allocation.attendant_id=actor.id
 join public.nozzles n on n.id=a.nozzle_id join public.fuel_products f on f.id=n.product_id join public.tanks t on t.id=n.supplying_tank_id
 where a.shift_id::text=entry.id::text and a.attendant_id=actor.id;
 return jsonb_build_object('shift',to_jsonb(entry),'pumps',pumps,'waiting_for_assignment',false);
end $$;

-- An assigned device may retry its own meter rows; it may never choose a new pump.
create or replace function app_private.enforce_shift_pump_authority() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; data jsonb:=to_jsonb(new); sid text:=data->>'shift_id'; pump uuid; entry public.shifts;
begin
 if coalesce(current_setting('role',true),'none') not in ('authenticated','anon') then return new; end if;
 select * into actor from public.profiles where id=public.authenticated_profile_id();
 if actor.role::text<>'attendant' then return new; end if;
 if tg_table_name='nozzles' then
  if not exists(select 1 from public.shift_pump_allocations a join public.shifts sh on sh.id=a.shift_id where a.nozzle_id=new.id and a.attendant_id=actor.id and sh.status::text='open') then raise exception 'This pump is not assigned to your open shift'; end if;
  return new;
 end if;
 if tg_table_name='shifts' then
  if tg_op='INSERT' or new.opened_by<>actor.id or not exists(select 1 from public.shift_pump_allocations where shift_id=new.id and attendant_id=actor.id) then raise exception 'Only a manager can assign a shift'; end if;
  return new;
 end if;
 select * into entry from public.shifts where id::text=sid and opened_by=actor.id;
 if entry.id is null or not exists(select 1 from public.shift_pump_allocations where shift_id=entry.id and attendant_id=actor.id) then raise exception 'Manager pump assignment required'; end if;
 if tg_table_name='shift_nozzle_assignments' then
  if not exists(select 1 from public.shift_pump_allocations where shift_id=entry.id and nozzle_id=new.nozzle_id and attendant_id=actor.id) or
    not exists(select 1 from public.shift_nozzle_assignments where shift_id::text=entry.id::text and nozzle_id=new.nozzle_id and attendant_id=actor.id) then raise exception 'This pump was not assigned by your manager'; end if;
  if new.attendant_id<>actor.id then raise exception 'Assignment owner cannot change'; end if;
  if tg_op='UPDATE' and (new.assigned_by is distinct from old.assigned_by or new.assigned_at is distinct from old.assigned_at) then raise exception 'Manager assignment cannot be changed'; end if;
  if tg_op='UPDATE' and (to_jsonb(new)-array['submitted_at','is_opening_confirmed','litres_sold','expected_sales_value']) is distinct from (to_jsonb(old)-array['submitted_at','is_opening_confirmed','litres_sold','expected_sales_value']) and
   exists(select 1 from public.shift_pump_allocations allocation join public.shifts later on later.id=allocation.shift_id where allocation.nozzle_id=new.nozzle_id and later.id<>entry.id and later.opened_at>coalesce(entry.opened_at,entry.created_at) and later.status::text<>'assigned') then raise exception 'The next shift has started; submitted meter readings are locked'; end if;
 else
  if tg_op='INSERT' and entry.status::text<>'open' then raise exception 'This shift is no longer open for sales'; end if;
  pump:=nullif(data->>'nozzle_id','')::uuid;
  if pump is not null and not exists(select 1 from public.shift_pump_allocations where shift_id=entry.id and nozzle_id=pump and attendant_id=actor.id) then raise exception 'This pump is not assigned to you'; end if;
  if data->>'nozzle_number' is not null and not exists(select 1 from public.shift_pump_allocations a join public.nozzles n on n.id=a.nozzle_id where a.shift_id=entry.id and n.nozzle_number=(data->>'nozzle_number')::integer) then raise exception 'This pump is not assigned to you'; end if;
  if tg_table_name='remittances' and exists(select 1 from public.shift_nozzle_assignments where shift_id::text=entry.id::text and (closing_reading is null or not is_opening_confirmed)) then raise exception 'Submit closing readings for every assigned pump before handover'; end if;
 end if;
 return new;
end $$;
revoke all on function app_private.enforce_shift_pump_authority() from public,anon,authenticated;
do $$ declare tab text; begin
 foreach tab in array array['nozzles','shifts','shift_nozzle_assignments','credit_sales','shift_adjustments','interim_cash_drops','shift_pos_transactions','remittances'] loop
 execute format('create trigger assignment_authority before insert or update on public.%I for each row execute function app_private.enforce_shift_pump_authority()',tab);
 end loop;
end $$;

create or replace function public.app_edit_starting_meter(p_nozzle_id uuid,p_name text,p_reading numeric,p_reason text) returns boolean
language plpgsql security definer set search_path='' as $$
declare pump public.nozzles; actor public.profiles;
begin
 select * into pump from public.nozzles where id=p_nozzle_id for update;
 actor:=public.app_require_actor(pump.station_id,array['director']);
 if p_reading is null or p_reading<0 or p_reading>=1000000000000 or p_reading::text in ('NaN','Infinity','-Infinity') or length(trim(p_reason)) not between 3 and 2000 or length(trim(p_name)) not between 1 and 80 or p_name ~ '[[:cntrl:]]' then raise exception 'Enter a valid meter reading, name and reason'; end if;
 if exists(select 1 from public.shift_nozzle_assignments a join public.shifts sh on sh.id::text=a.shift_id::text where a.nozzle_id=pump.id and sh.status::text<>'assigned') or exists(select 1 from public.credit_sales where nozzle_id=pump.id) then raise exception 'This pump has trading history. Its starting meter is locked; use an audited operational correction'; end if;
 update public.nozzles set latest_meter_reading=p_reading,display_name=trim(p_name) where id=pump.id;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'administration',pump.station_id,'nozzles',pump.id::text,'STARTING_METER',jsonb_build_object('old_reading',pump.latest_meter_reading,'new_reading',p_reading,'reason',trim(p_reason)));
 return true;
end $$;
revoke all on function public.app_edit_starting_meter(uuid,text,numeric,text) from public,anon;
grant execute on function public.app_edit_starting_meter(uuid,text,numeric,text) to authenticated;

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
 return result;
end $$;
revoke all on function public.app_my_staff_records(timestamptz,uuid) from public,anon;
grant execute on function public.app_my_staff_records(timestamptz,uuid) to authenticated;

create or replace function public.app_company_station_overview() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor public.profiles; rows jsonb;
begin
 select * into actor from public.profiles where id=public.authenticated_profile_id();
 if actor.id is null or not actor.is_active or actor.role::text<>'director' then raise exception 'Director access required' using errcode='42501'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'code',s.code,'name',s.name,'is_active',s.is_active,
 'today_sales',coalesce((select sum(r.expected_sales_value) from public.remittances r join public.shifts sh on sh.id::text=r.shift_id::text where sh.station_id::text in (s.id::text,s.code) and sh.business_date=(now() at time zone 'Africa/Lagos')::date),0),
 'pending_handovers',(select count(*) from public.remittances r join public.shifts sh on sh.id::text=r.shift_id::text where sh.station_id::text in (s.id::text,s.code) and r.status='submitted'),
 'reported_cash_today',coalesce((select sum(r.cash_declared) from public.remittances r join public.shifts sh on sh.id::text=r.shift_id::text where sh.station_id::text in (s.id::text,s.code) and sh.business_date=(now() at time zone 'Africa/Lagos')::date),0),
 'customer_credit',coalesce((select sum(outstanding_balance) from public.credit_customers where station_id=s.id),0),
 'last_safe_count',(select jsonb_build_object('amount',physical_total_counted,'business_date',business_date) from public.daily_cash_counts where station_id=s.id and physical_total_counted is not null order by business_date desc,created_at desc limit 1),
 'stock_litres',coalesce((select sum(current_dip_litres) from public.tanks where station_id=s.id and is_active),0),
 'pending_deposits',coalesce((select sum(amount) from public.bank_deposits where station_id=s.id and not coalesce(is_confirmed,false)),0),
 'active_staff',(select count(*) from public.profiles where station_id=s.id and is_active),
 'active_shifts',(select count(*) from public.shifts where station_id::text in (s.id::text,s.code) and status::text='open'),
 'pumps',(select count(*) from public.nozzles where station_id=s.id and is_active),
 'dips_missing',(select count(*) from public.tanks where station_id=s.id and is_active and (last_daily_dip_at is null or (last_daily_dip_at at time zone 'Africa/Lagos')::date<>(now() at time zone 'Africa/Lagos')::date))
 ) order by s.name),'[]'::jsonb) into rows from public.stations s;
 return jsonb_build_object('stations',rows,'as_of',now(),'business_date',(now() at time zone 'Africa/Lagos')::date);
end $$;
revoke all on function public.app_company_station_overview() from public,anon;
grant execute on function public.app_company_station_overview() to authenticated;
create or replace function public.app_shift_assignment_options(p_station_id uuid,p_business_date date,p_shift_type public.shift_type) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform public.app_require_actor(p_station_id,array['manager','director']);
 return jsonb_build_object(
 'staff',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',full_name) order by full_name),'[]'::jsonb) from public.profiles where station_id=p_station_id and role::text='attendant' and is_active),
 'pumps',(select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'name',n.display_name,'product',f.code,'meter',n.latest_meter_reading) order by n.nozzle_number),'[]'::jsonb) from public.nozzles n join public.fuel_products f on f.id=n.product_id where n.station_id=p_station_id and n.is_active),
 'assignments',(select coalesce(jsonb_agg(jsonb_build_object('shift_id',s.id,'attendant_id',a.attendant_id,'attendant_name',p.full_name,'pump_id',a.nozzle_id,'status',s.status,'business_date',a.business_date,'shift_type',a.shift_type)),'[]'::jsonb)
 from public.shift_pump_allocations a join public.shifts s on s.id=a.shift_id join public.profiles p on p.id=a.attendant_id where a.station_id=p_station_id and a.released_at is null and ((a.business_date=p_business_date and a.shift_type=p_shift_type) or s.status::text='open')));
end $$;
revoke all on function public.app_shift_assignment_options(uuid,date,public.shift_type) from public,anon;
grant execute on function public.app_shift_assignment_options(uuid,date,public.shift_type) to authenticated;

create or replace function app_private.protect_direct_meter_edit() returns trigger
language plpgsql set search_path='' as $$
begin
 if current_user in ('authenticated','anon') and (public.app_current_profile()).role::text in ('manager','director') and new.latest_meter_reading is distinct from old.latest_meter_reading then
  raise exception 'Use the audited starting meter editor; trading meters cannot be rewritten';
 end if;
 return new;
end $$;
revoke all on function app_private.protect_direct_meter_edit() from public,anon,authenticated;
create trigger audited_meter_edit before update on public.nozzles for each row execute function app_private.protect_direct_meter_edit();
create or replace function app_private.protect_direct_shift_lifecycle() returns trigger
language plpgsql set search_path='' as $$
begin
 if current_user in ('authenticated','anon') then raise exception 'Only a manager can assign a shift; use assigned shift start and handover actions'; end if;
 return new;
end $$;
revoke all on function app_private.protect_direct_shift_lifecycle() from public,anon,authenticated;
create trigger protected_shift_lifecycle before insert or update on public.shifts for each row execute function app_private.protect_direct_shift_lifecycle();
notify pgrst,'reload schema';

-- Handover releases physical pumps even while cashier review remains pending.
create or replace function app_private.release_handed_over_pumps() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.status::text in ('closing_pending','closed','verified') and old.status::text='open' then
  update public.shift_pump_allocations set released_at=coalesce(new.closed_at,now()) where shift_id=new.id and released_at is null;
 end if;
 return new;
end $$;
revoke all on function app_private.release_handed_over_pumps() from public,anon,authenticated;
create trigger release_handed_over_pumps after update on public.shifts for each row execute function app_private.release_handed_over_pumps();

-- Closing readings and meter roll-forward commit together. A retry after handover
-- acknowledges identical readings without rewinding the next attendant's meter.
create or replace function public.app_save_assigned_closing_readings(p_shift_id uuid,p_readings jsonb)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor public.profiles; entry public.shifts; item jsonb; assigned public.shift_nozzle_assignments;
begin
 select * into actor from public.profiles where id=public.authenticated_profile_id() and is_active;
 if actor.id is null or actor.role::text<>'attendant' then raise exception 'Attendant access required'; end if;
 perform 1 from public.profiles where id=actor.id for update;
 perform 1 from public.nozzles n join public.shift_pump_allocations a on a.nozzle_id=n.id where a.shift_id=p_shift_id order by n.id for update of n;
 select * into entry from public.shifts where id=p_shift_id and opened_by=actor.id for update;
 if entry.id is null or not exists(select 1 from public.shift_pump_allocations where shift_id=entry.id and attendant_id=actor.id) then raise exception 'Manager pump assignment required'; end if;
 perform public.app_require_actor((select station_id from public.shift_pump_allocations where shift_id=entry.id limit 1),array['attendant']);
 if p_readings is null or jsonb_typeof(p_readings)<>'array' or jsonb_array_length(p_readings)=0 or
 jsonb_array_length(p_readings)<>(select count(*) from public.shift_pump_allocations where shift_id=entry.id) or
 jsonb_array_length(p_readings)<>(select count(distinct value->>'pumpId') from jsonb_array_elements(p_readings)) then raise exception 'Submit readings for every assigned pump'; end if;
 for item in select value from jsonb_array_elements(p_readings) loop
  select * into assigned from public.shift_nozzle_assignments where shift_id::text=entry.id::text and nozzle_id=(item->>'pumpId')::uuid and attendant_id=actor.id for update;
  if assigned.id is null or (item->>'openingReading')::numeric is distinct from assigned.opening_reading or
    (item->>'pricePerLitre')::numeric is distinct from assigned.price_per_litre or
    coalesce((item->>'carriedLitres')::numeric,0) is distinct from coalesce(assigned.carried_litres,0) or
    coalesce((item->>'carriedSalesValue')::numeric,0) is distinct from coalesce(assigned.carried_sales_value,0) then raise exception 'Assigned opening readings and prices cannot change'; end if;
  if item->>'closingReading' is null or (item->>'closingReading')::numeric<assigned.opening_reading or
   (item->>'closingReading')::numeric>=1000000000000 or (item->>'closingReading') in ('NaN','Infinity','-Infinity') then raise exception 'Enter a valid closing reading'; end if;
  if entry.status::text<>'open' then
   if assigned.closing_reading is distinct from (item->>'closingReading')::numeric or not assigned.is_opening_confirmed then raise exception 'Submitted readings cannot change after handover'; end if;
  else
   update public.shift_nozzle_assignments set closing_reading=(item->>'closingReading')::numeric,is_opening_confirmed=true,submitted_at=now() where id=assigned.id;
   update public.nozzles set latest_meter_reading=(item->>'closingReading')::numeric where id=assigned.nozzle_id;
  end if;
 end loop;
 return true;
end $$;
revoke all on function public.app_save_assigned_closing_readings(uuid,jsonb) from public,anon;
grant execute on function public.app_save_assigned_closing_readings(uuid,jsonb) to authenticated;

commit;
