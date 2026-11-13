begin;
alter table public.profiles add column cashier_enabled boolean not null default false;
alter table public.profiles add constraint manager_cashier_only check (not cashier_enabled or role::text='manager');
alter table public.tanks add column last_dip_at timestamptz, add column last_daily_dip_at timestamptz;

create table public.responsibility_audit (
 id uuid primary key default gen_random_uuid(), actor_id uuid not null references public.profiles(id),
 primary_role text not null, responsibility text not null, station_id uuid references public.stations(id),
 target_table text not null, target_id text not null, operation text not null, recorded_at timestamptz not null default now(),
 details jsonb not null default '{}'::jsonb
);
create index responsibility_audit_actor_idx on public.responsibility_audit(actor_id,recorded_at desc);
create index responsibility_audit_station_idx on public.responsibility_audit(station_id,recorded_at desc);
alter table public.responsibility_audit enable row level security;
revoke all on public.responsibility_audit from public,anon,authenticated;
grant select on public.responsibility_audit to authenticated;
create policy director_reads_responsibility_audit on public.responsibility_audit for select to authenticated
 using (exists(select 1 from public.profiles where id=public.authenticated_profile_id() and role::text='director' and is_active));

create or replace function app_private.protect_cashier_permission() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles;
begin
 if (tg_op='INSERT' and not new.cashier_enabled) or
    (tg_op='UPDATE' and new.cashier_enabled=old.cashier_enabled) then return new; end if;
 -- An authenticated/anonymous request never gets the SQL maintenance bypass.
 if coalesce(current_setting('role',true),'none') not in ('authenticated','anon') then return new; end if;
 select * into actor from public.profiles where id=public.authenticated_profile_id();
 if actor.id is null or not actor.is_active or actor.role::text<>'director' then
  raise exception 'Only the director can change cashier access' using errcode='42501'; end if;
 insert into public.responsibility_audit(actor_id,primary_role,responsibility,station_id,target_table,target_id,operation,details)
 values(actor.id,actor.role::text,'administration',new.station_id,'profiles',new.id::text,tg_op,jsonb_build_object('cashier_enabled',new.cashier_enabled));
 return new;
end $$;
revoke all on function app_private.protect_cashier_permission() from public,anon,authenticated;
create trigger protect_cashier_permission before insert or update on public.profiles for each row execute function app_private.protect_cashier_permission();

create or replace function public.app_set_manager_cashier_enabled(p_profile_id uuid,p_enabled boolean) returns boolean
language plpgsql security definer set search_path='' as $$
declare actor public.profiles; target public.profiles;
begin
 select * into actor from public.profiles where id=public.authenticated_profile_id();
 if actor.id is null or not actor.is_active or actor.role::text<>'director' then
  raise exception 'Only the director can change cashier access' using errcode='42501'; end if;
 select * into target from public.profiles where id=p_profile_id for update;
 if target.id is null or target.role::text<>'manager' or p_enabled is null then raise exception 'Choose a manager'; end if;
 update public.profiles set cashier_enabled=p_enabled,updated_at=now() where id=target.id;
 return p_enabled;
end $$;
revoke all on function public.app_set_manager_cashier_enabled(uuid,boolean) from public,anon;
grant execute on function public.app_set_manager_cashier_enabled(uuid,boolean) to authenticated;

create or replace function public.current_staff_profile() returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',p.id,'auth_user_id',p.auth_user_id,'display_name',p.display_name,
 'full_name',p.full_name,'role',p.role,'station_id',p.station_id,'station_name',coalesce(s.name,''),
 'is_active',p.is_active,'cashier_enabled',p.cashier_enabled)
 from public.profiles p left join public.stations s on s.id=p.station_id
 where p.id=(select public.authenticated_profile_id()) and (p.role::text='director' or s.is_active)
$$;

revoke all on function public.current_staff_profile() from public,anon;
grant execute on function public.current_staff_profile() to authenticated;

-- Run at the write boundary, including writes made inside existing SECURITY DEFINER RPCs.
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
  if tg_op='INSERT' and actor.role::text='attendant' and new.attendant_id=actor.id and new.acknowledged_by is null and new.acknowledged_at is null then return new; end if;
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
create trigger cashier_permission before insert or update on public.daily_cash_counts for each row execute function app_private.guard_cashier_work();
create trigger cashier_permission before insert or update on public.bank_deposits for each row execute function app_private.guard_cashier_work();
create trigger cashier_permission before insert or update on public.credit_repayments for each row execute function app_private.guard_cashier_work();
create trigger cashier_permission before insert or update on public.remittances for each row execute function app_private.guard_cashier_work();
create trigger cashier_permission before insert or update on public.interim_cash_drops for each row execute function app_private.guard_cashier_work();

create or replace function public.app_record_tank_dip(p_entry jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare tank public.tanks; actor public.profiles; prior public.tank_dips;
 entry_id uuid:=(p_entry->>'id')::uuid; value numeric:=(p_entry->>'physical_dip_litres')::numeric;
 measured_at timestamptz:=coalesce((p_entry->>'recorded_at')::timestamptz,now());
 stick numeric:=(p_entry->>'dip_stick_cm')::numeric;
begin
 select * into tank from public.tanks where station_id=(p_entry->>'station_id')::uuid and code=p_entry->>'tank_code' and is_active for update;
 if tank.id is null then raise exception 'Station tank not found'; end if;
 actor:=public.app_require_actor(tank.station_id,array['manager','director']);
 select * into prior from public.tank_dips where id=entry_id;
 if found then
  if prior.tank_id<>tank.id::text or prior.recorded_by is distinct from actor.id or prior.physical_dip_litres is distinct from value then
   raise exception 'Tank dip identity conflict'; end if;
  return entry_id;
 end if;
 if value is null or value<0 or value>tank.capacity_litres or value::text in ('NaN','Infinity','-Infinity') or
    measured_at>now()+interval '5 minutes' or not isfinite(measured_at) or
    (stick is not null and (stick<0 or stick::text in ('NaN','Infinity','-Infinity'))) then raise exception 'Invalid physical dip'; end if;
 insert into public.tank_dips(id,tank_id,recorded_at,recorded_by,physical_dip_litres,dip_stick_cm,book_stock_litres,variance_litres)
 values(entry_id,tank.id::text,measured_at,actor.id,value,stick,tank.calculated_stock_litres,value-tank.calculated_stock_litres);
 update public.tanks set
  current_dip_litres=case when last_dip_at is null or measured_at>=last_dip_at then value else current_dip_litres end,
  last_dip_at=greatest(last_dip_at,measured_at),
  last_daily_dip_at=case when actor.role::text='manager' then greatest(last_daily_dip_at,measured_at) else last_daily_dip_at end
 where id=tank.id;
 return entry_id;
end $$;
revoke all on function public.app_record_tank_dip(jsonb) from public,anon;
grant execute on function public.app_record_tank_dip(jsonb) to authenticated;
-- Timestamp columns are server-owned; clients must use the measurement RPC.
revoke update on public.tanks from authenticated;

-- Delivery and supply-switch measurements update measurement freshness only.
-- They never complete the manager's daily audit.
do $$
declare definition text; changed text;
begin
 definition:=pg_get_functiondef('public.app_record_fuel_delivery(jsonb)'::regprocedure);
 changed:=replace(definition,'current_dip_litres=after_dip where id=tank.id','current_dip_litres=after_dip,last_dip_at=now() where id=tank.id');
 if changed=definition then raise exception 'Unexpected delivery function definition'; end if;
 execute changed;
 definition:=pg_get_functiondef('public.app_record_tank_changeover(jsonb)'::regprocedure);
 changed:=replace(definition,'set current_dip_litres=case','set last_dip_at=now(),current_dip_litres=case');
 if changed=definition then raise exception 'Unexpected changeover function definition'; end if;
 execute changed;
end $$;
commit;
