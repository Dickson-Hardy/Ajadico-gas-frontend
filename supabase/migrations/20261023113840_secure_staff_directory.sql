-- Keep the staff projection available without granting access to private profile fields.
begin;
create schema if not exists app_private;
revoke all on schema app_private from public,anon,authenticated;
grant usage on schema app_private to authenticated;
create or replace function app_private.station_staff_directory()
returns setof public.station_staff_directory
language sql stable security definer set search_path='' as $$
 select p.id,p.station_id,p.display_name,p.full_name,p.role,p.is_active,p.created_at,s.name as station_name
 from public.profiles p left join public.stations s on s.id=p.station_id
 where p.is_active and public.authenticated_profile_id() is not null
   and public.app_user_can_access_station(p.station_id);
$$;
revoke all on function app_private.station_staff_directory() from public,anon,authenticated;
grant execute on function app_private.station_staff_directory() to authenticated;
create or replace view public.station_staff_directory with (security_invoker=true) as
select * from app_private.station_staff_directory();
revoke all on public.station_staff_directory from public,anon;
grant select on public.station_staff_directory to authenticated;

-- Pin legacy function resolution without changing their existing SQL bodies.
do $$ declare f record; begin
 for f in select oid::regprocedure as signature,proname,prorettype='trigger'::regtype as is_trigger
   from pg_proc where pronamespace='public'::regnamespace and proname in
   ('is_central_admin','dispatch_push_notification_webhook','app_price_directive_fill',
    'app_drop_fk','app_retype_text','app_retype_int','audit_pump_name','bind_adjustment_pump','snapshot_credit_pump_name') loop
   execute format('alter function %s set search_path=pg_catalog,public,extensions,pg_temp',f.signature);
   if f.is_trigger or f.proname in ('app_drop_fk','app_retype_text','app_retype_int') then
     execute format('revoke all on function %s from public,anon,authenticated',f.signature);
   elsif f.proname='is_central_admin' then
     execute format('revoke all on function %s from public,anon',f.signature);
     execute format('grant execute on function %s to authenticated',f.signature);
   end if;
 end loop;
end $$;
notify pgrst,'reload schema';
commit;
