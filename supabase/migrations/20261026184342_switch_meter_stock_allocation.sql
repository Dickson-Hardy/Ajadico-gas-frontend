begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
create index if not exists tank_changeovers_station_time_idx on public.tank_changeovers(station_id,created_at);

-- Preserve the tank at first saved reading, even if routing changes later.
alter table public.shift_nozzle_assignments add column stock_tank_code text;
update public.shift_nozzle_assignments a set stock_tank_code=t.code
 from public.nozzles n join public.tanks t on t.id=n.supplying_tank_id where n.id=a.nozzle_id;
create or replace function public.app_capture_assignment_stock_tank()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if TG_OP='UPDATE' and old.stock_tank_code is not null then new.stock_tank_code:=old.stock_tank_code;
 else select t.code into new.stock_tank_code from public.nozzles n join public.tanks t
   on t.id=n.supplying_tank_id where n.id=new.nozzle_id; end if;
 return new;
end $$;
revoke all on function public.app_capture_assignment_stock_tank() from public,anon,authenticated;
create trigger aa_capture_assignment_stock_tank before insert or update on public.shift_nozzle_assignments
 for each row execute function public.app_capture_assignment_stock_tank();

create or replace function public.app_switched_shift_stock(p_shift text,p_attendant uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare sh public.shifts; branch uuid; a record; event record; totals jsonb:='{}';
 origin numeric; cursor_reading numeric; finish numeric; supplying text; volume numeric;
begin
 select * into sh from public.shifts where id::text=p_shift;
 select id into branch from public.stations where id::text=sh.station_id::text or code=sh.station_id::text;
 if branch is null then raise exception 'Shift station unavailable'; end if;
 for a in select * from public.shift_nozzle_assignments where shift_id::text=p_shift and attendant_id=p_attendant loop
   origin:=a.opening_reading-coalesce(a.carried_litres,0);
   cursor_reading:=origin; finish:=a.closing_reading;
   if finish is null or origin<0 or finish<origin then raise exception 'Save valid closing readings before handover'; end if;
   -- The first later switch identifies the source even if its cutoff is beyond
   -- this closing reading (for example a delayed tablet synchronisation).
   select c.from_tank_code into supplying from public.tank_changeovers c
     where c.station_id=branch and c.created_at>=sh.opened_at and c.switch_readings ? a.nozzle_id::text
       and (c.switch_readings->>a.nozzle_id::text)::numeric>=origin
     order by c.created_at,c.id limit 1;
   supplying:=coalesce(supplying,a.stock_tank_code);
   if supplying is null then raise exception 'Reading tank identity unavailable'; end if;
   for event in select c.*, (c.switch_readings->>a.nozzle_id::text)::numeric as cutoff
     from public.tank_changeovers c where c.station_id=branch and c.created_at>=sh.opened_at
       and c.switch_readings ? a.nozzle_id::text
       and (c.switch_readings->>a.nozzle_id::text)::numeric between origin and finish
     order by c.created_at,c.id loop
     if event.cutoff<cursor_reading or event.from_tank_code<>supplying then
       raise exception 'Tank switch readings are out of sequence'; end if;
     volume:=event.cutoff-cursor_reading;
     totals:=jsonb_set(totals,array[supplying],to_jsonb(coalesce((totals->>supplying)::numeric,0)+volume));
     supplying:=event.to_tank_code; cursor_reading:=event.cutoff;
   end loop;
   totals:=jsonb_set(totals,array[supplying],to_jsonb(coalesce((totals->>supplying)::numeric,0)+finish-cursor_reading));
 end loop;
 return coalesce((select jsonb_agg(jsonb_build_object('tank_code',key,'litres',value::numeric))
   from jsonb_each_text(totals)),'[]'::jsonb);
end $$;
revoke all on function public.app_switched_shift_stock(text,uuid) from public,anon,authenticated;

create or replace function public.app_reconcile_switched_stock()
returns trigger language plpgsql security definer set search_path='' as $$
declare branch uuid; actor public.profiles;
begin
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
create trigger aa_reconcile_switched_stock before insert or update of metered_stock on public.remittances
 for each row execute function public.app_reconcile_switched_stock();
notify pgrst,'reload schema';
commit;
