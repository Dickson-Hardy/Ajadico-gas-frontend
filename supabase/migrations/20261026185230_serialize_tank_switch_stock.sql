begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
create or replace function public.app_reconcile_switched_stock()
returns trigger language plpgsql security definer set search_path='' as $$
declare branch uuid; actor public.profiles;
begin
 -- Share the same branch lock as the switch operation before reading its audit.
 select b.id into branch from public.shifts sh join public.stations b
   on (b.id::text=sh.station_id::text or b.code=sh.station_id::text)
   where sh.id::text=new.shift_id::text for update of b;
 if exists(select 1 from public.shifts sh join public.stations b
     on (b.id::text=sh.station_id::text or b.code=sh.station_id::text)
     join public.shift_nozzle_assignments a on a.shift_id::text=sh.id::text
     join public.tank_changeovers c on c.station_id=b.id and c.created_at>=sh.opened_at
       and c.switch_readings ? a.nozzle_id::text
     where sh.id::text=new.shift_id::text and a.attendant_id=new.attendant_id) then
   if current_setting('role',true) in ('anon','authenticated') then
     select b.id into branch from public.shifts sh join public.stations b
       on (b.id::text=sh.station_id::text or b.code=sh.station_id::text) where sh.id::text=new.shift_id::text;
     actor:=public.app_require_actor(branch,array['attendant','cashier','manager','director']);
     if actor.role::text='attendant' and (new.attendant_id<>actor.id or not exists(select 1 from public.shifts
       where id::text=new.shift_id::text and opened_by=actor.id)) then
       raise exception 'Handover ownership mismatch' using errcode='42501'; end if;
   end if;
   new.metered_stock:=public.app_switched_shift_stock(new.shift_id::text,new.attendant_id);
 end if;
 return new;
end $$;
revoke all on function public.app_reconcile_switched_stock() from public,anon,authenticated;

notify pgrst,'reload schema';
commit;
