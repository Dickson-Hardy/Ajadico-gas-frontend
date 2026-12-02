-- Field operations, 2 December 2026.
-- 1. Branch managers may enter pump price changes for their own station
--    (directors for any station). The server stamps who changed the price and
--    when it takes effect; clients cannot backdate a price.
-- 2. Directors decide, per credit customer, whether a signed requisition slip
--    photo is required for each credit sale. The server enforces it.
-- 3. Daily dips are checked dip-to-dip: expected stock is the previous dip
--    adjusted by the recorded movement since then (sales, deliveries, returns).
-- Additive only. Requires every earlier migration, including 20261103151630.
begin;

-- 1. Prices ------------------------------------------------------------------
do $$
declare guard text:='public.authenticated_profile_id() is not null and (public.app_user_can_access_station(station_id)) and (public.app_current_profile()).role::text = any (array[''manager'',''director''])';
begin
  drop policy if exists verified_insert on public.fuel_prices;
  drop policy if exists verified_update on public.fuel_prices;
  execute format('create policy verified_insert on public.fuel_prices for insert to authenticated with check (%s)',guard);
  execute format('create policy verified_update on public.fuel_prices for update to authenticated using (%s) with check (%s)',guard,guard);
end $$;

create or replace function app_private.stamp_price_change() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles;
begin
  if coalesce(current_setting('role',true),'none') not in ('authenticated','anon') then return new; end if;
  select * into actor from public.profiles where id=public.authenticated_profile_id();
  if actor.id is null or not actor.is_active or actor.role::text not in ('manager','director') then
    raise exception 'Only an active manager or director can change prices' using errcode='42501';
  end if;
  if actor.role::text='manager' and actor.station_id is distinct from new.station_id then
    raise exception 'Managers can only change prices at their own station' using errcode='42501';
  end if;
  -- Server time decides when a price starts; a queued client time cannot backdate it.
  new.authorized_at:=now();
  new.effective_from:=now();
  if exists(select 1 from information_schema.columns where table_schema='public'
            and table_name='fuel_prices' and column_name='authorised_by') then
    new.authorised_by:=left(coalesce(nullif(btrim(actor.full_name),''),actor.display_name)||' ('||actor.role::text||')',100);
  end if;
  return new;
end $$;
revoke all on function app_private.stamp_price_change() from public,anon,authenticated;
-- Named to run after app_price_directive_fill (triggers fire alphabetically).
drop trigger if exists app_price_stamp_change on public.fuel_prices;
create trigger app_price_stamp_change before insert on public.fuel_prices
  for each row execute function app_private.stamp_price_change();

-- 2. Credit requisition slips -----------------------------------------------
alter table public.credit_customers
  add column if not exists requires_requisition_slip boolean not null default true;
grant update(requires_requisition_slip) on public.credit_customers to authenticated;

create or replace function app_private.guard_requisition_setting() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles;
begin
  if coalesce(current_setting('role',true),'none') not in ('authenticated','anon') then return new; end if;
  if (tg_op='INSERT' and new.requires_requisition_slip is distinct from true) or
     (tg_op='UPDATE' and new.requires_requisition_slip is distinct from old.requires_requisition_slip) then
    select * into actor from public.profiles where id=public.authenticated_profile_id();
    if actor.id is null or not actor.is_active or actor.role::text<>'director' then
      raise exception 'Only a director can change whether a requisition slip is required' using errcode='42501';
    end if;
  end if;
  return new;
end $$;
revoke all on function app_private.guard_requisition_setting() from public,anon,authenticated;
drop trigger if exists requisition_setting_guard on public.credit_customers;
create trigger requisition_setting_guard before insert or update on public.credit_customers
  for each row execute function app_private.guard_requisition_setting();

create or replace function app_private.require_credit_requisition() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if coalesce((select requires_requisition_slip from public.credit_customers where id=new.customer_id),true)
     and nullif(btrim(coalesce(new.signed_requisition_url,'')),'') is null then
    raise exception 'A signed requisition slip photo is required for this customer';
  end if;
  return new;
end $$;
revoke all on function app_private.require_credit_requisition() from public,anon,authenticated;
drop trigger if exists credit_requisition_required on public.credit_sales;
create trigger credit_requisition_required before insert on public.credit_sales
  for each row execute function app_private.require_credit_requisition();

-- 3. Dip-to-dip check --------------------------------------------------------
alter table public.tank_dips add column if not exists previous_dip_litres numeric(14,2);
alter table public.tank_dips add column if not exists previous_dip_at timestamptz;
alter table public.tank_dips add column if not exists expected_litres numeric(14,2);
alter table public.tank_dips add column if not exists dip_to_dip_difference_litres numeric(14,2);

create or replace function public.app_record_tank_dip(p_entry jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare tank public.tanks; actor public.profiles; prior public.tank_dips; last_dip public.tank_dips;
 entry_id uuid:=(p_entry->>'id')::uuid; value numeric:=(p_entry->>'physical_dip_litres')::numeric;
 measured_at timestamptz:=coalesce((p_entry->>'recorded_at')::timestamptz,now());
 stick numeric:=(p_entry->>'dip_stick_cm')::numeric; expected numeric;
begin
 select * into tank from public.tanks where station_id=(p_entry->>'station_id')::uuid and code=p_entry->>'tank_code' and is_active for update;
 if tank.id is null then raise exception 'Station tank not found'; end if;
 actor:=public.app_require_actor(tank.station_id,array['manager']);
 select * into prior from public.tank_dips where id=entry_id;
 if found then
  if prior.tank_id<>tank.id::text or prior.recorded_by is distinct from actor.id or prior.physical_dip_litres is distinct from value then
   raise exception 'Tank dip identity conflict'; end if;
  return entry_id;
 end if;
 if value is null or value<0 or value>tank.capacity_litres or value::text in ('NaN','Infinity','-Infinity') or
    measured_at>now()+interval '5 minutes' or not isfinite(measured_at) or
    (stick is not null and (stick<0 or stick::text in ('NaN','Infinity','-Infinity'))) then raise exception 'Invalid physical dip'; end if;
 -- Previous dip on this tank. Calculated stock moves only through recorded sales,
 -- deliveries, returns and switches, so its change since that dip is the
 -- movement the new dip should show.
 select * into last_dip from public.tank_dips
  where tank_id=tank.id::text and recorded_at<measured_at and book_stock_litres is not null and physical_dip_litres is not null
  order by recorded_at desc limit 1;
 if last_dip.id is not null then
  expected:=last_dip.physical_dip_litres+(tank.calculated_stock_litres-last_dip.book_stock_litres);
 end if;
 insert into public.tank_dips(id,tank_id,recorded_at,recorded_by,physical_dip_litres,dip_stick_cm,book_stock_litres,variance_litres,
   previous_dip_litres,previous_dip_at,expected_litres,dip_to_dip_difference_litres)
 values(entry_id,tank.id::text,measured_at,actor.id,value,stick,tank.calculated_stock_litres,value-tank.calculated_stock_litres,
   last_dip.physical_dip_litres,last_dip.recorded_at,expected,case when expected is null then null else value-expected end);
 update public.tanks set
  current_dip_litres=case when last_dip_at is null or measured_at>=last_dip_at then value else current_dip_litres end,
  last_dip_at=greatest(last_dip_at,measured_at),
  last_daily_dip_at=greatest(last_daily_dip_at,measured_at)
 where id=tank.id;
 return entry_id;
end $$;
revoke all on function public.app_record_tank_dip(jsonb) from public,anon;
grant execute on function public.app_record_tank_dip(jsonb) to authenticated;

notify pgrst,'reload schema';
commit;
