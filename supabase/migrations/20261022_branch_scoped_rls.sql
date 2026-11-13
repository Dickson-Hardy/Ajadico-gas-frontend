-- Verified staff identity is the sole authorization proof. Station headers are context only.
-- Requires 20261015_company_onboarding and 20261016_named_pumps.
--
-- Deploy together with 20261023..20261025, the tablet-login edge function,
-- and the matching client. Rehearse on a staging clone; never reapply bootstrap.
begin;
alter table public.attendant_salary_adjustments add column if not exists station_id uuid references public.stations(id);
alter table public.attendant_shortages add column if not exists station_id uuid references public.stations(id);

-- The notification feed is company wide; the column is optional context.
do $$
begin
  if to_regclass('public.app_notifications') is not null then
    alter table public.app_notifications add column if not exists station_id uuid references public.stations(id);
  end if;
end $$;

create or replace function public.app_current_profile()
returns public.profiles language sql stable security definer set search_path='' as $$
  select p from public.profiles p where p.id=public.authenticated_profile_id();
$$;
create or replace function public.app_user_can_access_station(p_station_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.profiles p where p.id=public.authenticated_profile_id()
    and (p.role::text='director' or (p_station_id is not null and p.station_id=p_station_id)));
$$;
create or replace function public.app_branch_matches(p_code text,p_station_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select public.app_user_can_access_station(coalesce(p_station_id,
    (select id from public.stations where code=p_code or id::text=p_code limit 1)));
$$;
create or replace function public.app_storage_branch_matches(p_folder text)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.stations s where s.id::text=p_folder
    and public.app_user_can_access_station(s.id));
$$;
revoke all on function public.app_current_profile() from public,anon;
revoke all on function public.app_user_can_access_station(uuid) from public,anon;
revoke all on function public.app_branch_matches(text,uuid) from public,anon;
revoke all on function public.app_storage_branch_matches(text) from public,anon;
grant execute on function public.app_current_profile(),public.app_user_can_access_station(uuid),
 public.app_branch_matches(text,uuid),public.app_storage_branch_matches(text) to authenticated;
-- The restrictive storage policy is also evaluated for anonymous requests.
-- This helper still returns false without an authenticated active profile.
grant execute on function public.app_storage_branch_matches(text) to anon;

-- Cashiers need colleague names for custody review, without exposing PIN hashes,
-- Auth mappings, salaries, phone numbers or guarantor details.
create or replace view public.station_staff_directory as
select p.id,p.station_id,p.display_name,p.full_name,p.role,p.is_active,p.created_at,s.name as station_name
from public.profiles p left join public.stations s on s.id=p.station_id
where p.is_active and public.authenticated_profile_id() is not null
  and public.app_user_can_access_station(p.station_id);
revoke all on public.station_staff_directory from public,anon;
grant select on public.station_staff_directory to authenticated;

-- Remove additive legacy permissive policies before installing the canonical policies.
-- Each rule carries the columns its expression reads. If a column is absent in the
-- deployed database the rule degrades to a director-only view instead of aborting
-- the whole transaction, and the operator is told which table needs attention.
do $$
declare r record; rule record; scope text; write_rule text; expr text; dep text;
        missing boolean; deps text;
begin
  for rule in select * from (values
    ('stations','public.app_user_can_access_station(id)','director',''),
    ('profiles','(id=public.authenticated_profile_id() or ((public.app_current_profile()).role::text in (''manager'',''director'') and public.app_user_can_access_station(station_id)))','director','profiles.station_id'),
    ('shifts','public.app_branch_matches(station_id::text,null)','attendant,cashier,manager,director','shifts.station_id'),
    ('shift_nozzle_assignments','exists(select 1 from public.shifts s where s.id::text=shift_id::text and public.app_branch_matches(s.station_id::text,null))','attendant','shift_nozzle_assignments.shift_id,shifts.station_id'),
    ('remittances','exists(select 1 from public.shifts s where s.id::text=shift_id::text and public.app_branch_matches(s.station_id::text,null))','attendant,cashier,manager,director','remittances.shift_id,shifts.station_id'),
    ('remittance_evidence','exists(select 1 from public.remittances r join public.shifts s on s.id::text=r.shift_id::text where r.id=remittance_id and public.app_branch_matches(s.station_id::text,null))','attendant,cashier,manager,director','remittance_evidence.remittance_id'),
    ('interim_cash_drops','public.app_branch_matches(station_id::text,null)','attendant,cashier,manager,director','interim_cash_drops.station_id'),
    ('shift_pos_transactions','public.app_branch_matches(station_id::text,null)','attendant','shift_pos_transactions.station_id'),
    ('daily_cash_counts','public.app_user_can_access_station(station_id)','cashier,manager,director','daily_cash_counts.station_id'),
    ('bank_deposits','public.app_user_can_access_station(station_id)','cashier,manager,director','bank_deposits.station_id'),
    ('credit_customers','public.app_user_can_access_station(station_id)','manager,director','credit_customers.station_id'),
    ('credit_sales','exists(select 1 from public.shifts s where s.id::text=shift_id::text and public.app_branch_matches(s.station_id::text,null))','','credit_sales.shift_id,shifts.station_id'),
    ('credit_repayments','public.app_user_can_access_station(station_id)','','credit_repayments.station_id'),
    ('fuel_prices','public.app_user_can_access_station(station_id)','director','fuel_prices.station_id'),
    ('fuel_products','true','director',''),
    ('tanks','public.app_user_can_access_station(station_id)','manager,director','tanks.station_id'),
    ('pumps','public.app_user_can_access_station(station_id)','manager,director','pumps.station_id'),
    ('nozzles','exists(select 1 from public.pumps p where p.id::text=pump_id::text and public.app_user_can_access_station(p.station_id))','attendant,manager,director','nozzles.pump_id,pumps.station_id'),
    ('tank_dips','exists(select 1 from public.tanks t where t.id::text=tank_id::text and public.app_user_can_access_station(t.station_id))','','tank_dips.tank_id,tanks.code,tanks.station_id'),
    ('tank_changeovers','public.app_user_can_access_station(station_id)','manager,director','tank_changeovers.station_id'),
    ('expenses','public.app_user_can_access_station(station_id)','cashier,manager,director','expenses.station_id'),
    ('branch_expenses','public.app_branch_matches(station_id::text,null)','cashier,manager,director','branch_expenses.station_id'),
    ('attendant_salary_adjustments','public.app_user_can_access_station(station_id)','cashier,manager,director','attendant_salary_adjustments.station_id'),
    ('attendant_shortages','public.app_user_can_access_station(station_id) and ((public.app_current_profile()).role::text=''director'' or attendant_id=public.authenticated_profile_id()::text)','','attendant_shortages.station_id'),
    ('monthly_payroll_settlements','public.app_user_can_access_station(station_id) and ((public.app_current_profile()).role::text=''director'' or attendant_id=public.authenticated_profile_id())','','monthly_payroll_settlements.station_id'),
    ('fuel_deliveries','public.app_user_can_access_station(station_id)','','fuel_deliveries.station_id'),
    ('fuel_returns','exists(select 1 from public.tanks t where t.id::text=tank_id::text and public.app_user_can_access_station(t.station_id))','','fuel_returns.tank_id,tanks.code,tanks.station_id'),
    ('tank_deliveries','public.app_user_can_access_station(station_id)','','tank_deliveries.station_id'),
    ('app_notifications','public.app_user_can_access_station(station_id)','attendant,cashier,manager,director','app_notifications.station_id')
  ) as v(tab,expression,roles,deps) loop
    if to_regclass('public.'||rule.tab) is null then continue; end if;
    missing := false;
    deps := coalesce(rule.deps,'');
    foreach dep in array string_to_array(deps, ',') loop
      if dep = '' then continue; end if;
      if not exists (
        select 1 from information_schema.columns
         where table_schema='public'
           and table_name=split_part(dep,'.',1)
           and column_name=split_part(dep,'.',2)
      ) then
        missing := true;
      end if;
    end loop;
    expr := rule.expression;
    if missing then
      raise notice 'branch scoped policy for % degraded to director-only view (missing column dependency: %)', rule.tab, deps;
      expr := 'public.app_user_can_access_station(null)';
    end if;
    for r in select policyname from pg_policies where schemaname='public' and tablename=rule.tab loop
      execute format('drop policy %I on public.%I',r.policyname,rule.tab);
    end loop;
    execute format('alter table public.%I enable row level security',rule.tab);
    execute format('revoke all on public.%I from public,anon,authenticated',rule.tab);
    execute format('grant select,insert,update on public.%I to authenticated',rule.tab);
    scope := 'public.authenticated_profile_id() is not null and ('||expr||')';
    write_rule := scope||format(' and (public.app_current_profile()).role::text=any(string_to_array(%L,'',''))',rule.roles);
    execute format('create policy verified_read on public.%I for select to authenticated using (%s)',rule.tab,scope);
    execute format('create policy verified_insert on public.%I for insert to authenticated with check (%s)',rule.tab,write_rule);
    execute format('create policy verified_update on public.%I for update to authenticated using (%s) with check (%s)',rule.tab,write_rule,write_rule);
  end loop;
end $$;
-- The sign-in station picker exposes only the active station directory.
grant select on public.stations to anon;
create policy station_login_directory on public.stations for select to anon using(is_active);
-- Staff creation is available to branch managers, but never permits promotion.
create policy manager_create_staff on public.profiles for insert to authenticated with check (
  (public.app_current_profile()).role::text='manager' and role::text in ('attendant','cashier')
  and public.app_user_can_access_station(station_id) and auth_user_id is null);
-- Inventory balances can only move through validated transaction RPCs.
revoke update on public.tanks from authenticated;
grant update(is_interlocked,is_active,capacity_litres) on public.tanks to authenticated;
revoke update on public.credit_customers from authenticated;
grant update(company_name,credit_limit,status,payment_terms_days) on public.credit_customers to authenticated;

-- Even a director cannot use ordinary profile updates to relink an Auth identity.
-- Auth mapping is already protected by profiles_protect_auth_mapping.
-- The legacy balance-delta RPC has no transaction identity; retire its public entry point.
revoke all on function public.app_add_credit_outstanding(uuid,numeric) from public,anon,authenticated;
-- All PIN verification now goes through the rate-limited service-only endpoint.
revoke all on function public.attendant_pin_login(uuid,uuid,text) from public,anon,authenticated;

-- Existing public storage policies cannot bypass this restrictive boundary.
update storage.buckets set public=false where id in
 ('remittance-evidence','delivery-waybills','expense-receipts','bank-teller-slips','calibration-evidence','credit-requisitions');
drop policy if exists verified_evidence_boundary on storage.objects;
create policy verified_evidence_boundary on storage.objects as restrictive for all to public
 using(bucket_id not in ('remittance-evidence','delivery-waybills','expense-receipts','bank-teller-slips','calibration-evidence','credit-requisitions')
   or (auth.uid() is not null and public.app_storage_branch_matches((storage.foldername(name))[1])))
 with check(bucket_id not in ('remittance-evidence','delivery-waybills','expense-receipts','bank-teller-slips','calibration-evidence','credit-requisitions')
   or (auth.uid() is not null and public.app_storage_branch_matches((storage.foldername(name))[1])));
drop policy if exists verified_evidence_access on storage.objects;
create policy verified_evidence_access on storage.objects for all to authenticated
 using(public.app_storage_branch_matches((storage.foldername(name))[1]))
 with check(public.app_storage_branch_matches((storage.foldername(name))[1]));
notify pgrst,'reload schema';
commit;
