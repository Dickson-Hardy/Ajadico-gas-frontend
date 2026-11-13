begin;
alter table public.daily_cash_counts add column other_cash_outflows numeric(14,2) not null default 0;

-- Existing enum value 'director' remains the canonical Admin/Director identity.
update public.profiles set role='director' where role::text='admin';
alter table public.profiles add constraint canonical_admin_role check(role::text<>'admin');
create table public.branch_cash_handovers (
 id uuid primary key, station_id uuid not null references public.stations(id),
 business_date date not null, amount numeric(14,2) not null check(amount>0 and amount<1000000000000),
 sender_id uuid not null references public.profiles(id), sender_name text not null,
 recipient_id uuid not null references public.profiles(id), recipient_name text not null,
 notes text not null default '', created_at timestamptz not null default now(),
 status text not null default 'pending' check(status in ('pending','confirmed','flagged')),
 counted_amount numeric(14,2) check(counted_amount>=0 and counted_amount<1000000000000),
 reviewed_at timestamptz, review_note text,
 check(sender_id<>recipient_id)
);
create index branch_cash_handover_station_idx on public.branch_cash_handovers(station_id,business_date);
create index branch_cash_handover_recipient_idx on public.branch_cash_handovers(recipient_id,status);

create table public.salary_payment_authorizations (
 id uuid primary key, station_id uuid not null references public.stations(id),
 employee_id uuid not null references public.profiles(id), employee_name text not null,
 period_start date not null check(period_start=date_trunc('month',period_start)::date),
 amount numeric(14,2) not null check(amount>0 and amount<1000000000000),
 approved_by uuid not null references public.profiles(id), approved_by_name text not null,
 approved_at timestamptz not null default now(), approval_note text not null,
 settlement_id text references public.attendant_shortages(id),
 status text not null default 'approved' check(status in ('approved','paid')),
 paid_by uuid references public.profiles(id), paid_by_name text, paid_at timestamptz,
 payment_source text check(payment_source in ('branch_cash','admin_cash','bank_transfer')),
 payment_reference text, payment_id uuid unique,
 unique(employee_id,period_start),
 check((status='approved' and paid_by is null and paid_at is null and payment_source is null and payment_id is null)
    or (status='paid' and paid_by is not null and paid_at is not null and payment_source is not null and payment_id is not null))
);
create index salary_payment_station_idx on public.salary_payment_authorizations(station_id,status);
alter table public.branch_cash_handovers enable row level security;
alter table public.salary_payment_authorizations enable row level security;
revoke all on public.branch_cash_handovers,public.salary_payment_authorizations from public,anon,authenticated;
grant select on public.branch_cash_handovers,public.salary_payment_authorizations to authenticated;
create policy branch_cash_read on public.branch_cash_handovers for select to authenticated using (
 public.app_user_can_access_station(station_id) and (public.app_current_profile()).role::text in ('manager','cashier','director'));
create policy salary_payment_read on public.salary_payment_authorizations for select to authenticated using (
 ((public.app_current_profile()).role::text='director' or
 ((public.app_current_profile()).role::text='cashier' and public.app_user_can_access_station(station_id))));

-- Private helper is only called by validated RPCs. Audit preserves before/after.
create function app_private.audit_admin_work(p_station uuid,p_table text,p_id uuid,p_operation text,p_details jsonb)
returns void language sql security definer set search_path='' as $$
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 select id,role::text,'cash_custody',p_station,p_table,p_id::text,p_operation,p_details
 from public.profiles where id=public.authenticated_profile_id() and is_active
$$;
revoke all on function app_private.audit_admin_work(uuid,text,uuid,text,jsonb) from public,anon,authenticated;

create function public.app_create_admin_cash_handover(p_entry jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; recipient public.profiles; prior public.branch_cash_handovers;
 entry_id uuid:=(p_entry->>'id')::uuid; station uuid:=(p_entry->>'station_id')::uuid;
 value numeric:=(p_entry->>'amount')::numeric; day date:=(p_entry->>'business_date')::date;
begin
 actor:=public.app_require_actor(station,array['manager','cashier']);
 perform 1 from public.stations where id=station for update;
 if entry_id is null or value is null or value<=0 or value>=1000000000000 or value<>round(value,2) or
 day is null or day>(now() at time zone 'Africa/Lagos')::date then raise exception 'Enter a valid cash amount and business date'; end if;
 -- Serializes retries with the same ID before reading the immutable original.
 perform pg_advisory_xact_lock(hashtextextended(entry_id::text,0));
 select * into prior from public.branch_cash_handovers where id=entry_id;
 if found then
  if prior.sender_id<>actor.id or prior.station_id<>station or prior.amount<>value or prior.business_date<>day or
     prior.recipient_id<>(p_entry->>'recipient_id')::uuid or prior.notes<>coalesce(p_entry->>'notes','') then
   raise exception 'Cash handover identity conflict'; end if;
  return entry_id;
 end if;
 select * into recipient from public.profiles where id=(p_entry->>'recipient_id')::uuid and role::text='director' and is_active for share;
 if recipient.id is null then raise exception 'Choose an active admin recipient'; end if;
 insert into public.branch_cash_handovers(id,station_id,business_date,amount,sender_id,sender_name,recipient_id,recipient_name,notes)
 values(entry_id,station,day,value,actor.id,actor.full_name,recipient.id,recipient.full_name,coalesce(p_entry->>'notes',''));
 perform app_private.audit_admin_work(station,'branch_cash_handovers',entry_id,'CASH_HANDOVER_RECORDED',p_entry);
 return entry_id;
end $$;

create function public.app_review_admin_cash_handover(p_entry jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; handover public.branch_cash_handovers; value numeric:=(p_entry->>'counted_amount')::numeric;
 decision text:=p_entry->>'status'; note text:=btrim(coalesce(p_entry->>'review_note',''));
begin
 select * into handover from public.branch_cash_handovers where id=(p_entry->>'id')::uuid for update;
 actor:=public.app_require_actor(handover.station_id,array['director']);
 if handover.id is null or handover.recipient_id<>actor.id then raise exception 'Only the named admin can acknowledge this cash' using errcode='42501'; end if;
 if decision is null or decision not in ('confirmed','flagged') or value is null or value<0 or value>=1000000000000 or value<>round(value,2) then raise exception 'Enter a valid count and decision'; end if;
 if handover.status=decision and handover.counted_amount=value and handover.review_note=note then return handover.id; end if;
 if handover.status='confirmed' then
  if decision=handover.status and value=handover.counted_amount and note=handover.review_note then return handover.id; end if;
  raise exception 'This cash handover is already confirmed';
 end if;
 if (decision='flagged' or value<>handover.amount or handover.status='flagged') and note='' then raise exception 'Explain the difference or resolution'; end if;
 if decision='confirmed' and value<>handover.amount and handover.status<>'flagged' then raise exception 'Flag the difference before resolving it'; end if;
 update public.branch_cash_handovers set status=decision,counted_amount=value,review_note=note,reviewed_at=now() where id=handover.id;
 perform app_private.audit_admin_work(handover.station_id,'branch_cash_handovers',handover.id,'CASH_HANDOVER_REVIEW',jsonb_build_object('before',to_jsonb(handover),'decision',p_entry));
 return handover.id;
end $$;

create function public.app_approve_salary_payment(p_entry jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; staff public.profiles; prior public.salary_payment_authorizations; settlement public.attendant_shortages;
 station public.stations; period date:=(p_entry->>'period_start')::date; value numeric:=(p_entry->>'amount')::numeric;
 entry_id uuid:=(p_entry->>'id')::uuid; expected numeric; deductions numeric; credits numeric; adjustments jsonb;
begin
 select * into station from public.stations where id=(p_entry->>'station_id')::uuid and is_active;
 actor:=public.app_require_actor(station.id,array['director']);
 perform 1 from public.stations where id=station.id for update;
 select * into staff from public.profiles where id=(p_entry->>'employee_id')::uuid and station_id=station.id and is_active for update;
 if staff.id is null or staff.base_salary<=0 or period is null or period<>date_trunc('month',period)::date or
 period>date_trunc('month',now() at time zone 'Africa/Lagos')::date or entry_id is null or
 nullif(btrim(p_entry->>'approval_note'),'') is null then raise exception 'Choose active staff, a valid month and an approval note'; end if;
 select * into prior from public.salary_payment_authorizations where employee_id=staff.id and period_start=period;
 if found then
  if prior.id=entry_id and prior.amount=value and prior.approved_by=actor.id and prior.approval_note=btrim(p_entry->>'approval_note') then return entry_id; end if;
  raise exception 'Salary already approved for this employee and month';
 end if;
 expected:=staff.base_salary;
 if staff.role::text='attendant' then
  select * into settlement from public.attendant_shortages where attendant_id=staff.id::text and station_id=station.id and month_year=to_char(period,'FMMonth YYYY');
  if not found then
   perform 1 from public.attendant_salary_adjustments where attendant_id=staff.id and station_id=station.id for update;
   if exists(select 1 from public.attendant_salary_adjustments where attendant_id=staff.id and station_id=station.id and status='Pending Review'
      and coalesce(recorded_at,created_at)>=period and coalesce(recorded_at,created_at)<period+interval '1 month') then
    raise exception 'Review pending shift differences before approving salary'; end if;
   select coalesce(jsonb_agg(id),'[]'::jsonb),coalesce(sum(-amount) filter(where amount<0),0),coalesce(sum(amount) filter(where amount>0),0)
    into adjustments,deductions,credits from public.attendant_salary_adjustments where attendant_id=staff.id and station_id=station.id
     and status='Salary Deduction Approved' and coalesce(recorded_at,created_at)>=period and coalesce(recorded_at,created_at)<period+interval '1 month';
   expected:=greatest(staff.base_salary-deductions+credits,0);
   if value is distinct from expected then raise exception 'Salary changed; refresh and review the amount'; end if;
   perform public.app_settle_payroll(jsonb_build_object('id',entry_id::text,'station_id',station.id,'attendant_id',staff.id,
    'period_start',period,'month_year',to_char(period,'FMMonth YYYY'),'base_salary',staff.base_salary,
    'total_shortages_deducted',deductions,'total_excesses_credited',credits,'adjustment_ids',adjustments));
   select * into settlement from public.attendant_shortages where id=entry_id::text;
  end if;
  expected:=settlement.net_payable;
 end if;
 if value is null or value<=0 or value<>expected then raise exception 'Salary changed; refresh and review the amount'; end if;
 insert into public.salary_payment_authorizations(id,station_id,employee_id,employee_name,period_start,amount,approved_by,approved_by_name,approval_note,settlement_id)
 values(entry_id,station.id,staff.id,staff.full_name,period,value,actor.id,actor.full_name,btrim(p_entry->>'approval_note'),settlement.id);
 perform app_private.audit_admin_work(station.id,'salary_payment_authorizations',entry_id,'SALARY_APPROVED',p_entry);
 return entry_id;
end $$;

create function public.app_pay_approved_salary(p_entry jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; salary public.salary_payment_authorizations;
 source text:=p_entry->>'payment_source'; reference text:=btrim(coalesce(p_entry->>'payment_reference','')); payment uuid:=(p_entry->>'payment_id')::uuid;
begin
 select * into salary from public.salary_payment_authorizations where id=(p_entry->>'id')::uuid for update;
 actor:=public.app_require_actor(salary.station_id,array['director','cashier']);
 perform 1 from public.stations where id=salary.station_id for update;
 if salary.id is null or payment is null or source is null or reference='' or
  (actor.role::text='cashier' and source not in ('branch_cash','bank_transfer')) or
  (actor.role::text='director' and source not in ('admin_cash','bank_transfer')) then raise exception 'Enter an allowed payment source and receipt or transfer reference'; end if;
 if salary.status='paid' then
  if salary.payment_id=payment and salary.paid_by=actor.id and salary.payment_source=source and salary.payment_reference=reference then return salary.id; end if;
  raise exception 'This salary has already been paid';
 end if;
 update public.salary_payment_authorizations set status='paid',paid_by=actor.id,paid_by_name=actor.full_name,paid_at=now(),payment_source=source,payment_reference=reference,payment_id=payment where id=salary.id;
 perform app_private.audit_admin_work(salary.station_id,'salary_payment_authorizations',salary.id,'SALARY_PAID',jsonb_build_object('before',to_jsonb(salary),'payment',p_entry));
 return salary.id;
end $$;

-- Includes pending and flagged handovers: these notes have already left the branch.
create function public.app_branch_cash_outflows(p_station_id uuid,p_business_date date) returns numeric
language plpgsql stable security definer set search_path='' as $$
begin
 perform public.app_require_actor(p_station_id,array['manager','cashier','director']);
 return coalesce((select sum(amount) from public.branch_cash_handovers where station_id=p_station_id and business_date=p_business_date),0)
 +coalesce((select sum(amount) from public.salary_payment_authorizations where station_id=p_station_id and status='paid' and payment_source='branch_cash' and (paid_at at time zone 'Africa/Lagos')::date=p_business_date),0);
end $$;

create function public.app_admin_work_options(p_station_id uuid,p_period date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor public.profiles;
begin
 actor:=public.app_require_actor(p_station_id,array['manager','cashier','director']);
 return jsonb_build_object(
 'admins',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',full_name) order by full_name),'[]'::jsonb) from public.profiles where role::text='director' and is_active),
 'staff',case when actor.role::text='director' then (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.full_name,'role',p.role,'base_salary',p.base_salary,
 'amount',coalesce((select net_payable from public.attendant_shortages where attendant_id=p.id::text and station_id=p_station_id and month_year=to_char(p_period,'FMMonth YYYY')),
 greatest(p.base_salary+coalesce((select sum(amount) from public.attendant_salary_adjustments where attendant_id=p.id and station_id=p_station_id and status='Salary Deduction Approved' and coalesce(recorded_at,created_at)>=p_period and coalesce(recorded_at,created_at)<p_period+interval '1 month'),0),0))
 ) order by p.full_name),'[]'::jsonb) from public.profiles p where p.station_id=p_station_id and p.is_active and p.base_salary>0) else '[]'::jsonb end);
end $$;

revoke all on function public.app_create_admin_cash_handover(jsonb),public.app_review_admin_cash_handover(jsonb),public.app_approve_salary_payment(jsonb),public.app_pay_approved_salary(jsonb),public.app_branch_cash_outflows(uuid,date),public.app_admin_work_options(uuid,date) from public,anon;
grant execute on function public.app_create_admin_cash_handover(jsonb),public.app_review_admin_cash_handover(jsonb),public.app_approve_salary_payment(jsonb),public.app_pay_approved_salary(jsonb),public.app_branch_cash_outflows(uuid,date),public.app_admin_work_options(uuid,date) to authenticated;

-- Daily dips are managerial. Keep the existing validated measurement transaction.
do $$ declare definition text; begin
 definition:=pg_get_functiondef('public.app_record_tank_dip(jsonb)'::regprocedure);
 if position('array[''manager'',''director'']' in definition)=0 then raise exception 'Unexpected daily dip function'; end if;
 execute replace(definition,'array[''manager'',''director'']','array[''manager'']');
end $$;

-- Cashier collection cannot be performed under Admin/Director identity.
-- Existing bank confirmation and documented review of an already reviewed shift remain available.
create or replace function app_private.guard_cashier_work() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; station uuid; row_data jsonb:=to_jsonb(new); prior jsonb;
begin
 if coalesce(current_setting('role',true),'none') not in ('authenticated','anon') then return new; end if;
 select * into actor from public.profiles where id=public.authenticated_profile_id();
 if tg_op='UPDATE' then prior:=to_jsonb(old); end if;
 if tg_table_name='remittances' then
  if actor.role::text='attendant' and new.attendant_id=actor.id and new.verified_by is null and new.verified_at is null and new.cashier_notes is null then return new; end if;
  select st.id into station from public.shifts sh join public.stations st on st.id::text=sh.station_id::text or st.code=sh.station_id::text where sh.id::text=new.shift_id::text;
 elsif tg_table_name='interim_cash_drops' then
  if actor.role::text='attendant' and new.attendant_id=actor.id and new.status='pending' and new.acknowledged_by is null and new.acknowledged_at is null then return new; end if;
  select id into station from public.stations where id::text=row_data->>'station_id' or code=row_data->>'station_id';
 else station:=(row_data->>'station_id')::uuid;
 end if;
 if actor.id is null or not actor.is_active or not public.app_user_can_access_station(station) then raise exception 'Not authorized for this branch' using errcode='42501'; end if;
 if actor.role::text='director' then
  if not ((tg_table_name='bank_deposits' and tg_op='UPDATE') or
    (tg_table_name='remittances' and tg_op='UPDATE' and nullif(prior->>'verified_by','') is not null and nullif(btrim(row_data->>'cashier_notes'),'') is not null)) then
   raise exception 'Admin oversees cash; a cashier or assigned manager must receive attendant cash' using errcode='42501'; end if;
 elsif not (actor.role::text='cashier' or (actor.role::text='manager' and actor.cashier_enabled)) then
  raise exception 'Cashier access must be enabled by admin' using errcode='42501';
 end if;
 if tg_table_name='daily_cash_counts' then
  perform 1 from public.stations where id=station for update;
  new.expected_closing_cash:=new.expected_closing_cash+new.other_cash_outflows-public.app_branch_cash_outflows(station,new.business_date);
  new.other_cash_outflows:=public.app_branch_cash_outflows(station,new.business_date);
 end if;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'cashier',station,tg_table_name,row_data->>'id',tg_op,jsonb_build_object('before',prior,'after',row_data));
 return new;
end $$;
create policy managerial_daily_dips on public.tank_dips as restrictive for insert to authenticated
 with check ((public.app_current_profile()).role::text='manager');
create policy managerial_daily_dip_updates on public.tank_dips as restrictive for update to authenticated
 using ((public.app_current_profile()).role::text='manager') with check ((public.app_current_profile()).role::text='manager');

create function app_private.audit_salary_review() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; prior jsonb;
begin
 if coalesce(current_setting('role',true),'none') not in ('authenticated','anon') then return new; end if;
 if tg_op='UPDATE' then
  prior:=to_jsonb(old);
  if old.status is not distinct from new.status then return new; end if;
  if old.status like 'Settled in Payroll%' then raise exception 'This difference is already included in settled payroll'; end if;
 end if;
 if new.status not in ('Waived by Director','Salary Deduction Approved') and new.status not like 'Settled in Payroll%' then return new; end if;
 select * into actor from public.profiles where id=public.authenticated_profile_id() and is_active;
 if actor.id is null or actor.role::text<>'director' then raise exception 'Only admin can decide salary differences' using errcode='42501'; end if;
 if new.status='Waived by Director' and length(btrim(coalesce(new.decision_notes,'')))<3 then raise exception 'Explain why this difference is being waived'; end if;
 new.decided_by:=actor.id;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'payroll_review',new.station_id,'attendant_salary_adjustments',new.id::text,'SALARY_DIFFERENCE_REVIEW',jsonb_build_object('before',prior,'after',to_jsonb(new)));
 return new;
end $$;
revoke all on function app_private.audit_salary_review() from public,anon,authenticated;
create trigger audit_salary_review before insert or update on public.attendant_salary_adjustments for each row execute function app_private.audit_salary_review();

-- Extend the existing company read model without changing its sales/stock formulas.
do $$ declare definition text; needle text:=$needle$'pending_deposits',coalesce$needle$; begin
 definition:=pg_get_functiondef('public.app_company_station_overview()'::regprocedure);
 if position(needle in definition)=0 then raise exception 'Unexpected company overview function'; end if;
 execute replace(definition,needle,$replacement$
 'pending_admin_handovers',(select count(*) from public.branch_cash_handovers where station_id=s.id and status<>'confirmed'),
 'pending_admin_cash_amount',coalesce((select sum(amount) from public.branch_cash_handovers where station_id=s.id and status<>'confirmed'),0),
 'salary_payments_due',(select count(*) from public.salary_payment_authorizations where station_id=s.id and status='approved'),
 'pending_deposits',coalesce$replacement$);
end $$;
notify pgrst,'reload schema';
commit;
