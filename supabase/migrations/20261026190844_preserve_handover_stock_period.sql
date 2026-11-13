begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
-- A later shift or plumbing configuration must not reattribute an earlier handover.
create or replace function public.app_preserve_handover_time()
returns trigger language plpgsql set search_path='' as $$
begin
 if TG_OP='INSERT' then new.created_at:=transaction_timestamp();
 else new.created_at:=old.created_at; end if;
 return new;
end $$;
revoke all on function public.app_preserve_handover_time() from public,anon,authenticated;
create trigger a0_preserve_handover_time before insert or update on public.remittances
 for each row execute function public.app_preserve_handover_time();
create or replace function public.app_switched_shift_stock(p_shift text,p_attendant uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare sh public.shifts; branch uuid; a record; event record; totals jsonb:='{}';
 origin numeric; cursor_reading numeric; finish numeric; supplying text; volume numeric; handover_at timestamptz;
begin
 select * into sh from public.shifts where id::text=p_shift;
 select id into branch from public.stations where id::text=sh.station_id::text or code=sh.station_id::text;
 if branch is null then raise exception 'Shift station unavailable'; end if;
 select coalesce(min(created_at),transaction_timestamp()) into handover_at from public.remittances
   where shift_id::text=p_shift and attendant_id=p_attendant;
 for a in select * from public.shift_nozzle_assignments where shift_id::text=p_shift and attendant_id=p_attendant loop
   origin:=a.opening_reading-coalesce(a.carried_litres,0);
   cursor_reading:=origin; finish:=a.closing_reading;
   if finish is null or origin<0 or finish<origin then raise exception 'Save valid closing readings before handover'; end if;
   -- The first later switch identifies the source even if its cutoff is beyond
   -- this closing reading (for example a delayed tablet synchronisation).
   select c.from_tank_code into supplying from public.tank_changeovers c
     where c.station_id=branch and c.created_at>=sh.opened_at and c.created_at<=handover_at and c.switch_readings ? a.nozzle_id::text
       and (c.switch_readings->>a.nozzle_id::text)::numeric>=origin
     order by c.created_at,c.id limit 1;
   supplying:=coalesce(supplying,a.stock_tank_code);
   if supplying is null then raise exception 'Reading tank identity unavailable'; end if;
   for event in select c.*, (c.switch_readings->>a.nozzle_id::text)::numeric as cutoff
     from public.tank_changeovers c where c.station_id=branch and c.created_at>=sh.opened_at and c.created_at<=handover_at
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

notify pgrst,'reload schema';
commit;
