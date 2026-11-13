-- Managers may use the same branch-scoped, rate-limited PIN session flow.
-- Directors continue to use verified email sign-in.
-- Apply AFTER 20261024_tablet_sessions.sql (and the existing deployed chain).
-- This CLI-generated timestamp predates that legacy future-dated filename;
-- production uses the filename/checksum ledger and explicit deployment order.
-- PIN verification is service-only. The edge endpoint exchanges a verified PIN
-- for a real Supabase Auth session; no anonymous business access is granted.
begin;
create table if not exists public.tablet_pin_attempts(
  actor_key text primary key, failures integer not null default 0,
  locked_until timestamptz, updated_at timestamptz not null default now());
alter table public.tablet_pin_attempts enable row level security;
revoke all on public.tablet_pin_attempts from public,anon,authenticated;
create or replace function public.app_verify_tablet_pin(p_station_id uuid,p_identifier text,p_pin text)
returns jsonb language plpgsql security definer set search_path=public,extensions,pg_temp as $$
declare staff public.profiles; attempts public.tablet_pin_attempts; matches integer; v_actor_key text; valid boolean:=false;
begin
  if length(p_identifier)>100 or p_pin !~ '^[0-9]{4,8}$' then return jsonb_build_object('success',false); end if;
  select count(*) into matches from public.profiles where station_id=p_station_id and is_active and role::text in ('attendant','cashier','manager')
    and (id::text=p_identifier or lower(display_name)=lower(btrim(p_identifier)) or lower(full_name)=lower(btrim(p_identifier)) or phone=p_identifier);
  if matches=1 then
    select * into staff from public.profiles where station_id=p_station_id and is_active and role::text in ('attendant','cashier','manager')
      and (id::text=p_identifier or lower(display_name)=lower(btrim(p_identifier)) or lower(full_name)=lower(btrim(p_identifier)) or phone=p_identifier);
  end if;
  v_actor_key:=p_station_id::text||'/'||coalesce(staff.id::text,encode(sha256(convert_to(lower(btrim(p_identifier)),'UTF8')),'hex'));
  insert into public.tablet_pin_attempts(actor_key) values(v_actor_key) on conflict do nothing;
  select * into attempts from public.tablet_pin_attempts a where a.actor_key=v_actor_key for update;
  if attempts.locked_until>now() then return jsonb_build_object('success',false,'locked',true); end if;
  if staff.id is not null and exists(select 1 from public.stations where id=p_station_id and is_active) and
    not exists(select 1 from auth.users where id=staff.auth_user_id and banned_until>now()) then
    if staff.pin_hash ~ '^[a-f0-9]{64}$' then
      valid:=staff.pin_hash=encode(sha256(convert_to(p_pin,'UTF8')),'hex');
    elsif staff.pin_hash like '$2%' then
      valid:=crypt(p_pin,staff.pin_hash)=staff.pin_hash;
    end if;
  end if;
  if not coalesce(valid,false) then
    update public.tablet_pin_attempts set failures=case when locked_until is not null then 1 else failures+1 end,
      locked_until=case when locked_until is null and failures+1>=3 then now()+interval '15 minutes' else null end,
      updated_at=now() where tablet_pin_attempts.actor_key=v_actor_key;
    return jsonb_build_object('success',false);
  end if;
  update public.tablet_pin_attempts set failures=0,locked_until=null,updated_at=now()
    where tablet_pin_attempts.actor_key=v_actor_key;
  return jsonb_build_object('success',true,'profile',jsonb_build_object('id',staff.id,'auth_user_id',staff.auth_user_id,
    'display_name',staff.display_name,'full_name',staff.full_name,'role',staff.role,'station_id',staff.station_id,'is_active',true));
end $$;
create or replace function public.app_link_tablet_identity(p_profile_id uuid,p_auth_user_id uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
  update public.profiles set auth_user_id=p_auth_user_id where id=p_profile_id and is_active and role::text in ('attendant','cashier','manager')
    and (auth_user_id is null or auth_user_id=p_auth_user_id);
  if not found then raise exception 'Staff identity changed; sign in again'; end if;
end $$;
revoke all on function public.app_verify_tablet_pin(uuid,text,text),public.app_link_tablet_identity(uuid,uuid) from public,anon,authenticated;
grant execute on function public.app_verify_tablet_pin(uuid,text,text),public.app_link_tablet_identity(uuid,uuid) to service_role;
notify pgrst,'reload schema';
commit;

