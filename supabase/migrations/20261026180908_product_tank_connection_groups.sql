-- Same-product connection groups. Only one tank supplies a group at a time.
begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
alter table public.tanks add column supply_group text;
alter table public.tanks add constraint tank_supply_group_name check
  (supply_group is null or (length(btrim(supply_group)) between 1 and 80 and supply_group=btrim(supply_group)));
update public.tanks set supply_group='Default connection' where is_interlocked;
create index tanks_supply_group_idx on public.tanks(station_id,product_id,supply_group) where is_interlocked;

create or replace function public.app_normalize_tank_connection()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if TG_OP='UPDATE' and (new.is_interlocked is distinct from old.is_interlocked or new.supply_group is distinct from old.supply_group)
    and exists(select 1 from public.shifts sh join public.stations b on
      (sh.station_id::text=b.id::text or sh.station_id::text=b.code)
      where b.id=new.station_id and sh.status::text='open') then
    raise exception 'Configure tank connections between shifts'; end if;
  if new.is_interlocked then new.supply_group:=coalesce(nullif(btrim(new.supply_group),''),'Default connection');
  else new.supply_group:=null; end if;
  return new;
end $$;
revoke all on function public.app_normalize_tank_connection() from public,anon,authenticated;
create trigger normalize_tank_connection before insert or update of is_interlocked,supply_group on public.tanks
  for each row execute function public.app_normalize_tank_connection();

create or replace function public.app_validate_supply_groups()
returns trigger language plpgsql security definer set search_path='' as $$
declare branch uuid:=new.station_id;
begin
  perform 1 from public.stations where id=branch for update;
  if exists(select 1 from public.nozzles n join public.tanks t on t.id=n.supplying_tank_id
    where n.station_id=branch and n.is_active and
      (t.station_id<>n.station_id or t.product_id<>n.product_id or not t.is_active)) then
    raise exception 'Pump must use an active tank of the same product and station';
  end if;
  if exists(select 1 from public.nozzles n join public.tanks t on t.id=n.supplying_tank_id
    where n.station_id=branch and n.is_active and t.is_interlocked
    group by t.product_id,t.supply_group having count(distinct t.id)>1) then
    raise exception 'A connection group can have only one supplying tank';
  end if;
  return null;
end $$;
revoke all on function public.app_validate_supply_groups() from public,anon,authenticated;
create constraint trigger check_nozzle_supply_groups after insert or update on public.nozzles
  deferrable initially deferred for each row execute function public.app_validate_supply_groups();
create constraint trigger check_tank_supply_groups after insert or update on public.tanks
  deferrable initially deferred for each row execute function public.app_validate_supply_groups();

create table public.tank_connection_changes (
 id uuid primary key default gen_random_uuid(), station_id uuid not null references public.stations(id),
 product_code text not null, group_name text not null, configuration jsonb not null,
 configured_by uuid not null references public.profiles(id), created_at timestamptz not null default now()
);
alter table public.tank_connection_changes enable row level security;
revoke all on public.tank_connection_changes from public,anon,authenticated;
grant select on public.tank_connection_changes to authenticated;
create policy read_station_connections on public.tank_connection_changes for select to authenticated
 using(public.app_user_can_access_station(station_id));
create index tank_connection_changes_branch_idx on public.tank_connection_changes(station_id,created_at);

create or replace function public.app_guard_connected_tank_switch()
returns trigger language plpgsql security definer set search_path='' as $$
declare previous public.tanks; next_tank public.tanks;
begin
 if new.supplying_tank_id is not distinct from old.supplying_tank_id then return new; end if;
 select * into previous from public.tanks where id=old.supplying_tank_id;
 select * into next_tank from public.tanks where id=new.supplying_tank_id;
 if not(previous.is_interlocked or next_tank.is_interlocked) then return new; end if;
 if exists(select 1 from public.tank_changeovers c where c.xmin::text=pg_current_xact_id()::text
   and c.station_id=new.station_id and c.from_tank_code=previous.code and c.to_tank_code=next_tank.code
   and c.switch_readings ? new.id::text) then return new; end if;
 if exists(select 1 from public.tank_connection_changes c where c.xmin::text=pg_current_xact_id()::text
   and c.station_id=new.station_id and c.configuration->>'active_tank_code'=next_tank.code
   and (c.configuration->'nozzle_ids') ? new.id::text) then return new; end if;
 raise exception 'Use the audited tank connection or supplying-tank switch operation';
end $$;
revoke all on function public.app_guard_connected_tank_switch() from public,anon,authenticated;
create trigger guard_connected_tank_switch before update of supplying_tank_id on public.nozzles
 for each row execute function public.app_guard_connected_tank_switch();

create or replace function public.app_configure_tank_supply_group(p_entry jsonb)
returns boolean language plpgsql security definer set search_path='' as $$
declare branch public.stations; actor public.profiles; product uuid; active_tank uuid;
  group_name text:=btrim(p_entry->>'group_name'); codes text[]; meters uuid[];
begin
  select * into branch from public.stations where code=p_entry->>'station_code' for update;
  if branch.id is null then raise exception 'Station unavailable'; end if;
  actor:=public.app_require_actor(branch.id,array['manager','director']);
  select id into product from public.fuel_products where code=p_entry->>'product_code';
  if p_entry->>'release'='true' then
    if product is null or group_name is null or not exists(select 1 from public.tanks where
      station_id=branch.id and product_id=product and supply_group=group_name and is_interlocked) then
      raise exception 'Connection unavailable'; end if;
    if exists(select 1 from public.shifts where status::text='open' and
      (station_id::text=branch.id::text or station_id::text=branch.code)) then
      raise exception 'Configure connections between shifts'; end if;
    insert into public.tank_connection_changes(station_id,product_code,group_name,configuration,configured_by)
      values(branch.id,p_entry->>'product_code',group_name,p_entry,actor.id);
    update public.tanks set is_interlocked=false,supply_group=null where station_id=branch.id and
      product_id=product and supply_group=group_name and is_interlocked;
    return true;
  end if;
  select array_agg(value) into codes from jsonb_array_elements_text(p_entry->'tank_codes');
  select array_agg(value::uuid) into meters from jsonb_array_elements_text(p_entry->'nozzle_ids');
  if product is null or group_name is null or length(group_name) not between 1 and 80 or
    coalesce(cardinality(codes),0)<2 or coalesce(cardinality(meters),0)<1 or
    (select count(distinct x) from unnest(codes) x)<>cardinality(codes) or
    (select count(distinct x) from unnest(meters) x)<>cardinality(meters) then
    raise exception 'Choose at least two tanks, one pump and a connection name'; end if;
  if (select count(*) from public.tanks where station_id=branch.id and is_active and product_id=product and code=any(codes))<>cardinality(codes)
    or (select count(*) from public.nozzles where station_id=branch.id and is_active and product_id=product and id=any(meters))<>cardinality(meters)
    then raise exception 'Use tanks and pumps of the same product and station'; end if;
  select id into active_tank from public.tanks where station_id=branch.id and product_id=product
    and code=p_entry->>'active_tank_code' and code=any(codes) and is_active;
  if active_tank is null then raise exception 'Choose one supplying tank from this group'; end if;
  if exists(select 1 from public.shifts where status::text='open' and
      (station_id::text=branch.id::text or station_id::text=branch.code)) then
    raise exception 'Configure connections between shifts; use Switch supplying tank during a shift'; end if;
  if exists(select 1 from public.tanks where station_id=branch.id and product_id=product and
    is_interlocked and supply_group=group_name and not(code=any(codes))) then
    raise exception 'Include all tanks already in this connection group'; end if;
  if exists(select 1 from public.tanks t where t.station_id=branch.id and t.code=any(codes)
    and t.is_interlocked and t.supply_group<>group_name and exists(select 1 from public.tanks peer
      where peer.station_id=branch.id and peer.product_id=product and peer.supply_group=t.supply_group
        and peer.is_interlocked and not(peer.code=any(codes)))) then
    raise exception 'Include all tanks from an existing connection before renaming it'; end if;
  if exists(select 1 from public.nozzles n join public.tanks t on t.id=n.supplying_tank_id
    where n.station_id=branch.id and n.is_active and t.code=any(codes) and not(n.id=any(meters))) then
    raise exception 'Include every affected pump in this connection'; end if;
  insert into public.tank_connection_changes(station_id,product_code,group_name,configuration,configured_by)
    values(branch.id,p_entry->>'product_code',group_name,p_entry,actor.id);
  update public.stations set has_interlocked_tanks=true where id=branch.id;
  update public.tanks set is_interlocked=true,supply_group=group_name
    where station_id=branch.id and code=any(codes);
  update public.nozzles set supplying_tank_id=active_tank where station_id=branch.id and id=any(meters);
  return true;
end $$;
revoke all on function public.app_configure_tank_supply_group(jsonb) from public,anon;
grant execute on function public.app_configure_tank_supply_group(jsonb) to authenticated;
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
  if source.supply_group is null or source.supply_group is distinct from target.supply_group then
    raise exception 'Choose tanks in the same product connection group';
  end if;
  if exists(select 1 from public.nozzles n join public.tanks t on t.id=n.supplying_tank_id
      where n.station_id=branch.id and n.is_active and t.is_interlocked
        and t.product_id=source.product_id and t.supply_group=source.supply_group
        and t.id<>source.id) then
    raise exception 'Invalid transition pump: source is not the only supplying tank';
  end if;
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

notify pgrst,'reload schema';
commit;
