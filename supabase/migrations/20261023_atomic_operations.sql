-- Atomic, retry-safe business transactions. Apply after verified branch RLS.
begin;
alter table public.attendant_salary_adjustments add column if not exists station_id uuid references public.stations(id);
-- Existing ambiguous name-only deductions are retained for review, never auto-assigned.
create unique index if not exists payroll_staff_period_unique on public.attendant_shortages(attendant_id,station_name,month_year);
create or replace function public.app_require_actor(p_station uuid,p_roles text[])
returns public.profiles language plpgsql security definer set search_path='' as $$
declare actor public.profiles;
begin
  select * into actor from public.profiles where id=public.authenticated_profile_id();
  if actor.id is null or not(actor.role::text=any(p_roles)) or
     not public.app_user_can_access_station(p_station) then
    raise exception 'Not authorized for this operation' using errcode='42501';
  end if;
  return actor;
end $$;
revoke all on function public.app_require_actor(uuid,text[]) from public,anon,authenticated;

create or replace function public.app_record_credit_sale(p_entry jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare customer public.credit_customers; actor public.profiles; prior public.credit_sales;
  sale_id uuid:=(p_entry->>'id')::uuid; volume numeric:=(p_entry->>'litres')::numeric;
  value numeric:=(p_entry->>'totalAmount')::numeric; shift_row public.shifts; nozzle public.nozzles;
begin
  select * into customer from public.credit_customers where id=(p_entry->>'customerId')::uuid for update;
  if customer.id is null then raise exception 'Customer not found'; end if;
  actor:=public.app_require_actor(customer.station_id,array['attendant']);
  select * into prior from public.credit_sales where id=sale_id;
  if found then
    if prior.customer_id<>customer.id or prior.attendant_id<>actor.id or prior.amount<>value or prior.litres<>volume
      or prior.nozzle_id<>(p_entry->>'pumpId')::uuid or prior.shift_id::text<>p_entry->>'shiftId'
      then raise exception 'Credit transaction identity conflict'; end if;
    return sale_id;
  end if;
  select * into shift_row from public.shifts where id::text=p_entry->>'shiftId';
  select * into nozzle from public.nozzles where id=(p_entry->>'pumpId')::uuid;
  if shift_row.opened_by is distinct from actor.id or shift_row.status::text<>'open' or
     not exists(select 1 from public.stations s where s.id=customer.station_id and
       (s.id::text=shift_row.station_id::text or s.code=shift_row.station_id::text)) or
     nozzle.station_id is distinct from customer.station_id or not nozzle.is_active or
     value is null or value<=0 or value::text in ('NaN','Infinity','-Infinity') or
     volume is null or volume<=0 or volume::text in ('NaN','Infinity','-Infinity') or
     customer.outstanding_balance+value>customer.credit_limit then raise exception 'Invalid credit sale or credit limit exceeded'; end if;
  insert into public.credit_sales(id,shift_id,customer_id,attendant_id,nozzle_id,litres,amount,vehicle_number,driver_name,signed_requisition_url)
    values(sale_id,shift_row.id,customer.id,actor.id,nozzle.id,volume,value,
      p_entry->>'vehicleReg',p_entry->>'driverName',p_entry->'evidencePhotos'->>0);
  update public.credit_customers set outstanding_balance=coalesce(outstanding_balance,0)+value where id=customer.id;
  return sale_id;
end $$;

create or replace function public.app_record_credit_repayment(p_entry jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare customer public.credit_customers; actor public.profiles; prior public.credit_repayments;
  entry_id uuid:=(p_entry->>'id')::uuid; value numeric:=(p_entry->>'amount')::numeric;
  method text:=p_entry->>'paymentMethod';
begin
  select * into customer from public.credit_customers where id=(p_entry->>'customerId')::uuid for update;
  if customer.id is null then raise exception 'Customer not found'; end if;
  actor:=public.app_require_actor(customer.station_id,array['cashier','manager','director']);
  select * into prior from public.credit_repayments where id=entry_id;
  if found then
    if prior.customer_id<>customer.id or prior.amount<>value or prior.recorded_by<>actor.id or prior.payment_method<>method
      then raise exception 'Repayment identity conflict'; end if;
    return entry_id;
  end if;
  if value is null or value<=0 or value>coalesce(customer.outstanding_balance,0) or
     value::text in ('NaN','Infinity','-Infinity') or method is null or method not in ('cash','bank_transfer','cheque')
     then raise exception 'Invalid repayment or amount exceeds outstanding balance'; end if;
  insert into public.credit_repayments(id,customer_id,station_id,amount,payment_method,bank_reference,recorded_by)
    values(entry_id,customer.id,customer.station_id,value,method,p_entry->>'bankReference',actor.id);
  update public.credit_customers set outstanding_balance=outstanding_balance-value,last_payment_at=now() where id=customer.id;
  return entry_id;
end $$;

create or replace function public.app_record_fuel_delivery(p_entry jsonb)
returns text language plpgsql security definer set search_path='' as $$
declare tank public.tanks; actor public.profiles; prior public.tank_deliveries;
  entry_id text:=p_entry->>'id'; before_dip numeric:=(p_entry->>'dip_before')::numeric;
  after_dip numeric:=(p_entry->>'dip_after')::numeric; volume numeric;
begin
  select * into tank from public.tanks where station_id=(p_entry->>'station_id')::uuid and code=p_entry->>'tank_code' for update;
  if tank.id is null then raise exception 'Station tank not found'; end if;
  actor:=public.app_require_actor(tank.station_id,array['manager','director']);
  volume:=after_dip-before_dip;
  select * into prior from public.tank_deliveries where id=entry_id;
  if found then
    if prior.station_id<>tank.station_id or prior.tank_code<>tank.code or prior.received_litres<>volume
      then raise exception 'Delivery identity conflict'; end if;
    return entry_id;
  end if;
  if entry_id is null or before_dip is null or after_dip is null or volume<=0 or
     before_dip<0 or after_dip>tank.capacity_litres or volume::text in ('NaN','Infinity','-Infinity') or
     (p_entry->>'purchase_price')::numeric<=0 or (p_entry->>'stated_litres')::numeric<=0
    then raise exception 'Invalid delivery measurements'; end if;
  insert into public.tank_deliveries(id,station_id,tank_code,supplier,waybill_number,stated_litres,dip_before,dip_after,received_litres,discrepancy,purchase_price,waybill_references)
    values(entry_id,tank.station_id,tank.code,p_entry->>'supplier',p_entry->>'waybill_number',
      (p_entry->>'stated_litres')::numeric,before_dip,after_dip,volume,volume-(p_entry->>'stated_litres')::numeric,
      (p_entry->>'purchase_price')::numeric,coalesce(p_entry->'waybill_references','[]'::jsonb));
  update public.tanks set calculated_stock_litres=coalesce(calculated_stock_litres,0)+volume,current_dip_litres=after_dip where id=tank.id;
  return entry_id;
end $$;

create or replace function public.app_record_tank_dip(p_entry jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare tank public.tanks; entry_id uuid:=(p_entry->>'id')::uuid; value numeric:=(p_entry->>'physical_dip_litres')::numeric;
begin
  select * into tank from public.tanks where station_id=(p_entry->>'station_id')::uuid and code=p_entry->>'tank_code' for update;
  if tank.id is null then raise exception 'Station tank not found'; end if;
  perform public.app_require_actor(tank.station_id,array['manager','director']);
  if exists(select 1 from public.tank_dips where id=entry_id) then return entry_id; end if;
  if value is null or value<0 or value>tank.capacity_litres or value::text in ('NaN','Infinity','-Infinity') then raise exception 'Invalid physical dip'; end if;
  insert into public.tank_dips(id,tank_id,physical_dip_litres,dip_stick_cm,book_stock_litres,variance_litres)
    values(entry_id,tank.id::text,value,(p_entry->>'dip_stick_cm')::numeric,tank.calculated_stock_litres,value-tank.calculated_stock_litres);
  update public.tanks set current_dip_litres=value where id=tank.id;
  return entry_id;
end $$;

revoke all on function public.app_record_credit_sale(jsonb),public.app_record_credit_repayment(jsonb),
 public.app_record_fuel_delivery(jsonb),public.app_record_tank_dip(jsonb) from public,anon;
grant execute on function public.app_record_credit_sale(jsonb),public.app_record_credit_repayment(jsonb),
 public.app_record_fuel_delivery(jsonb),public.app_record_tank_dip(jsonb) to authenticated;

create or replace function public.app_settle_payroll(p_entry jsonb)
returns text language plpgsql security definer set search_path='' as $$
declare actor public.profiles; staff public.profiles; station public.stations; prior public.attendant_shortages;
  period date:=(p_entry->>'period_start')::date; ids uuid[]; deduction numeric; excess numeric; expected_count integer;
begin
  select * into station from public.stations where id=(p_entry->>'station_id')::uuid;
  actor:=public.app_require_actor(station.id,array['director']);
  select * into staff from public.profiles where id=(p_entry->>'attendant_id')::uuid and station_id=station.id and role::text='attendant' for update;
  if staff.id is null or not staff.is_active or staff.base_salary<=0 or period<>date_trunc('month',period)::date or
    to_char(period,'FMMonth YYYY')<>p_entry->>'month_year' then raise exception 'Invalid staff or payroll period'; end if;
  select * into prior from public.attendant_shortages where attendant_id=staff.id::text and station_name=station.name and month_year=p_entry->>'month_year';
  if found then
    if prior.id<>p_entry->>'id' then raise exception 'Payroll already settled for this staff member and month'; end if;
    return prior.id;
  end if;
  select coalesce(array_agg(value::uuid),'{}'::uuid[]) into ids from jsonb_array_elements_text(p_entry->'adjustment_ids');
  perform 1 from public.attendant_salary_adjustments where id=any(ids) for update;
  select count(*),coalesce(sum(-amount) filter(where amount<0),0),coalesce(sum(amount) filter(where amount>0),0)
    into expected_count,deduction,excess from public.attendant_salary_adjustments
    where id=any(ids) and attendant_id=staff.id and station_id=station.id and status='Salary Deduction Approved'
      and coalesce(recorded_at,created_at)>=period and coalesce(recorded_at,created_at)<period+interval '1 month';
  if expected_count<>cardinality(ids) or deduction is distinct from (p_entry->>'total_shortages_deducted')::numeric or
    excess is distinct from (p_entry->>'total_excesses_credited')::numeric or staff.base_salary is distinct from (p_entry->>'base_salary')::numeric
    then raise exception 'Payroll changed; refresh and review before settlement'; end if;
  insert into public.attendant_shortages(id,attendant_id,attendant_name,station_name,station_id,month_year,base_salary,
    total_shortages_deducted,total_excesses_credited,net_payable,carried_deficit,shortfall_shift_count,settled_by,settled_at,status)
    values(p_entry->>'id',staff.id::text,staff.display_name,station.name,station.id,p_entry->>'month_year',staff.base_salary,
      deduction,excess,greatest(staff.base_salary-deduction+excess,0),greatest(deduction-excess-staff.base_salary,0),
      expected_count,actor.display_name,now(),'Settled');
  update public.attendant_salary_adjustments set status='Settled in Payroll ('||(p_entry->>'month_year')||')' where id=any(ids);
  return p_entry->>'id';
end $$;
revoke all on function public.app_settle_payroll(jsonb) from public,anon;
grant execute on function public.app_settle_payroll(jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
