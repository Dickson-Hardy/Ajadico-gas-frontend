// Isolated PostgreSQL (PGlite) regression harness. Never connects to Supabase.
// npm install --prefix .dart_tool/sql-runtime @electric-sql/pglite@0.5.11
import { PGlite } from '../.dart_tool/sql-runtime/node_modules/@electric-sql/pglite/dist/index.js';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';

const db = new PGlite();
try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth; create schema storage; create schema extensions;
    create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,banned_until timestamptz);
    create function public.uuid_generate_v4() returns uuid language sql as $$select gen_random_uuid()$$;
    create table storage.buckets(id text primary key,name text,public boolean default false,
      file_size_limit bigint,allowed_mime_types text[]);
    create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text);
    alter table storage.objects enable row level security;
    create function storage.foldername(text) returns text[] language sql immutable as $$select string_to_array($1,'/')$$;
    grant usage on schema public,auth,storage to anon,authenticated,service_role;
    grant select,insert,update on storage.objects to anon,authenticated;
  `);
  const files = ['supabase/schema.sql','supabase/backend_bootstrap.sql',
    'supabase/migrations/20261013_delivery_evidence.sql',
    'supabase/migrations/20261013_operational_policy.sql',
    'supabase/migrations/20261014_shift_adjustments.sql',
    'supabase/migrations/20261015_company_onboarding.sql',
    'supabase/migrations/20261016_named_pumps.sql',
    'supabase/rls_policies.sql',
    'supabase/migrations/20261022_branch_scoped_rls.sql',
    'supabase/migrations/20261023_atomic_operations.sql',
    'supabase/migrations/20261024_tablet_sessions.sql',
    'supabase/migrations/20261025_shift_recovery.sql',
    'supabase/migrations/20261026_control_integrity.sql',
    'supabase/migrations/20261023113840_secure_staff_directory.sql',
    'supabase/migrations/20261023114656_manager_pin_sign_in.sql',
    'supabase/migrations/20261026180908_product_tank_connection_groups.sql',
    'supabase/migrations/20261026184342_switch_meter_stock_allocation.sql',
    'supabase/migrations/20261026185230_serialize_tank_switch_stock.sql',
    'supabase/migrations/20261026190844_preserve_handover_stock_period.sql',
    'supabase/migrations/20261028084159_manager_cashier_and_daily_dips.sql'];
  for (const file of files) {
    let sql = await readFile(new URL('../'+file,import.meta.url),'utf8');
    // Supabase installs these extensions. The harness uses PostgreSQL's native UUID generator;
    // cryptographic PIN issuance is separately tested at the edge boundary.
    sql = sql.replace(/^CREATE EXTENSION[^;]+;/gim,'');
    if (file.endsWith('/rls_policies.sql')) {
      // The old policy file also contains UUID comparisons invalid after bootstrap's
      // text conversion. Install its unconditional policies verbatim to test that
      // permissive legacy grants cannot survive the replacement migration.
      sql = [...sql.matchAll(/CREATE POLICY[\s\S]*?;/gi)]
        .map(m=>m[0]).filter(s=>/USING\s*\(\s*true\s*\)|WITH CHECK\s*\(\s*true\s*\)/i.test(s)).join('\n');
    }
    try { await db.exec(sql); } catch (e) { throw new Error(`${file}: ${e.message}`); }
    console.log('APPLIED '+file);
  }
  console.log('Database migrations compiled successfully.');
  await db.exec(`begin;
    insert into public.profiles(id,full_name,display_name,role,pin_hash) values
    ('99999999-0000-4000-8000-000000000001','PIN migration check','PIN migration check','director','0042'),
    ('99999999-0000-4000-8000-000000000002','Existing hash check','Existing hash check','director',repeat('a',64));`);
  const pinMigration=await readFile(new URL('../supabase/migrations/20261023113347_normalize_legacy_pin_hashes.sql',import.meta.url),'utf8');
  await db.exec(pinMigration.replace(/^\s*(begin|commit);\s*$/gim,''));
  await db.exec(pinMigration.replace(/^\s*(begin|commit);\s*$/gim,''));
  const pinCheck=await db.query(`select bool_and(case when id='99999999-0000-4000-8000-000000000001' then pin_hash=encode(sha256(convert_to('0042','UTF8')),'hex') else pin_hash=repeat('a',64) end) as ok from public.profiles where id in ('99999999-0000-4000-8000-000000000001','99999999-0000-4000-8000-000000000002')`);
  assert.equal(pinCheck.rows[0].ok,true);
  await db.exec('rollback;');
  console.log('PASS legacy PIN normalization preserves leading zeros and existing hashes and is idempotent');

 await db.exec(await readFile(new URL('../supabase/migrations/20261028153446_station_overview_staff_records_and_pump_assignment.sql',import.meta.url),'utf8'));
 const id=n=>`10000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
 const director=id(1), manager=id(2), attendant=id(3), other=id(4), cashier=id(5), a=id(10),b=id(11), pump=id(20),unused=id(21),foreign=id(22);
 await db.exec(`insert into auth.users(id,email,email_confirmed_at) values('${director}','director@local.invalid',now()),('${manager}','manager@local.invalid',now()),('${attendant}','staff@local.invalid',now()),('${other}','other@local.invalid',now()),('${cashier}','cashier@local.invalid',now());
 insert into public.stations(id,code,name) values('${a}','STA','Station A'),('${b}','STB','Station B');
 insert into public.profiles(id,auth_user_id,station_id,full_name,display_name,role,pin_hash,is_active,base_salary) values
 ('${director}','${director}',null,'Director','Director','director','test',true,0),
 ('${manager}','${manager}','${a}','Manager','Manager','manager','test',true,70000),
 ('${attendant}','${attendant}','${a}','Attendant','Attendant','attendant','test',true,50000),
 ('${other}','${other}','${a}','Other','Other','attendant','test',true,90000),
 ('${cashier}','${cashier}','${a}','Cashier','Cashier','cashier','test',true,0);
 insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres)
 select '${id(30)}','${a}','TA',id,30000,10000,10000 from public.fuel_products where code='PMS';
 insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres)
 select '${id(31)}','${b}','TB',id,30000,20000,20000 from public.fuel_products where code='PMS';
 insert into public.pumps(id,station_id,code) values('${id(40)}','${a}','P1'),('${id(41)}','${b}','P1');
 insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading)
 select '${pump}','${id(40)}','${a}',1,id,'${id(30)}','Pump A',100 from public.fuel_products where code='PMS';
 insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading)
 select '${unused}','${id(40)}','${a}',2,id,'${id(30)}','Pump B',200 from public.fuel_products where code='PMS';
 insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading)
 select '${foreign}','${id(41)}','${b}',1,id,'${id(31)}','Foreign',100 from public.fuel_products where code='PMS';
 insert into public.fuel_prices(station_id,product_id,price_per_litre,effective_from) select '${a}',id,1000,now()-interval '1 day' from public.fuel_products where code='PMS';`);
 async function scalar(sql){return Object.values((await db.query(sql)).rows[0])[0];}
 async function as(actor,action){await db.exec(`set role authenticated;select set_config('request.jwt.claim.sub','${actor}',false);`);try{return await action();}finally{await db.exec('reset role');}}
 const today=await scalar(`select (now() at time zone 'Africa/Lagos')::date::text`);
 const slot=await scalar(`select case when extract(hour from now() at time zone 'Africa/Lagos')<14 then 'morning' else 'afternoon_evening' end`);
 const callAssign=(staff,pumps=[pump],station=a,day=today,shift=slot)=>scalar(`select public.app_assign_shift_pumps('${station}','${staff}',array[${pumps.map(p=>`'${p}'::uuid`).join(',')}], '${day}','${shift}')`);
 const open=()=>scalar(`select public.app_open_or_resume_shift('${id(100)}','${a}')`);
 let passed=0;async function test(name,run){await run();console.log('PASS '+name);passed++;}
 await test('unassigned sign-in waits without creating a sales shift',async()=>{
  await as(attendant,async()=>{assert.equal((await open()).waiting_for_assignment,true);assert.equal(await scalar('select count(*)::int from public.shifts'),0);await assert.rejects(()=>callAssign(attendant),/Not authorized/i);});
 });
 await test('only management can correct an unused starting meter and every edit is audited',async()=>{
  await as(director,async()=>{assert.equal(await scalar(`select public.app_edit_starting_meter('${unused}','Pump B',250,'Correct the starting measurement')`),true);await assert.rejects(()=>db.exec(`update public.nozzles set latest_meter_reading=260 where id='${unused}'`),/audited starting meter/i);});
  await as(manager,()=>assert.rejects(()=>scalar(`select public.app_edit_starting_meter('${unused}','Pump B',260,'Wrong permission')`),/Not authorized/i));
  assert.equal(Number(await scalar(`select latest_meter_reading from public.nozzles where id='${unused}'`)),250);
  assert.equal(await scalar(`select count(*)::int from public.responsibility_audit where operation='STARTING_METER'`),1);
 });
 let assignedShift;
 await test('manager assigns an explicit subset, preserves station boundaries and blocks another attendant taking the same pump',async()=>{
  assignedShift=await as(manager,()=>callAssign(attendant));
  await as(manager,async()=>{
   await assert.rejects(()=>callAssign(other),/belongs to another/i);
   await assert.rejects(()=>callAssign(other,[foreign]),/Every pump/i);
   await assert.rejects(()=>callAssign(other,[foreign],b),/Not authorized/i);
  });
  await as(cashier,()=>assert.rejects(()=>callAssign(other,[unused]),/Not authorized/i));
  assert.equal(await scalar(`select assigned_by from public.shift_pump_allocations where shift_id='${assignedShift}'`),manager);
 });
 await test('attendant opens only the assigned pump and may not self-assign or advance an unassigned meter',async()=>{
  await as(attendant,async()=>{
   const result=await open();assert.equal(result.pumps.length,1);assert.equal(result.pumps[0].id,pump);assert.equal(result.shift.id,assignedShift);
   await assert.rejects(()=>db.exec(`insert into public.shift_nozzle_assignments(shift_id,nozzle_id,attendant_id,opening_reading,price_per_litre) values('${assignedShift}','${unused}','${attendant}',250,1000)`),/not assigned by your manager/i);
   await assert.rejects(()=>db.exec(`update public.nozzles set latest_meter_reading=300 where id='${unused}'`),/not assigned/i);
   await assert.rejects(()=>db.exec(`insert into public.shifts(station_id,business_date,shift_type,opened_by,status) values('STA',current_date+1,'${slot}','${attendant}','open')`),/Only a manager/i);
  });
  await as(manager,()=>assert.rejects(()=>callAssign(attendant,[pump,unused]),/already started/i));
  await as(director,()=>assert.rejects(()=>scalar(`select public.app_edit_starting_meter('${pump}','Pump A',1,'Attempt a history rewrite')`),/trading history/i));
 });
 await test('missing daily dips never block an assigned shift',async()=>{assert.equal(await scalar(`select last_daily_dip_at from public.tanks where id='${id(30)}'`),null);assert.equal(await scalar(`select status from public.shifts where id='${assignedShift}'`),'open');});
 await test('own records are private and the director overview includes every station',async()=>{
  const mine=await as(attendant,()=>scalar('select public.app_my_staff_records()'));assert.equal(mine.profile.id,attendant);assert.equal(Number(mine.profile.base_salary),50000);
  const theirs=await as(other,()=>scalar('select public.app_my_staff_records()'));assert.equal(theirs.profile.id,other);assert.equal(Number(theirs.profile.base_salary),90000);
  await as(manager,()=>assert.rejects(()=>scalar('select public.app_company_station_overview()'),/Director access/i));
  const overview=await as(director,()=>scalar('select public.app_company_station_overview()'));assert.equal(overview.stations.length,2);assert.equal(overview.stations.find(s=>s.id===a).stock_litres,10000);assert.equal(overview.stations.find(s=>s.id===b).stock_litres,20000);
 });

 await test('future plans can be cancelled and reassigned without changing an active shift',async()=>{
  const tomorrow=await scalar(`select ((now() at time zone 'Africa/Lagos')::date+1)::text`);
  const planned=await as(manager,()=>callAssign(other,[pump],a,tomorrow));
  await as(attendant,()=>assert.rejects(()=>scalar(`select public.app_cancel_shift_assignment('${planned}')`),/Not authorized/i));
  await as(manager,()=>scalar(`select public.app_cancel_shift_assignment('${planned}')`));
  assert.equal(await scalar(`select count(*)::int from public.shift_pump_allocations where shift_id='${planned}'`),0);
  assert.equal(await scalar(`select status from public.shifts where id='${assignedShift}'`),'open');
  assert.equal(await as(manager,()=>callAssign(other,[unused],a,tomorrow)),planned);
  await as(manager,()=>scalar(`select public.app_cancel_shift_assignment('${planned}')`));
 });
 await test('valid staff can sign in while a planned pump awaits handover or selling price setup',async()=>{
  const tomorrow=await scalar(`select ((now() at time zone 'Africa/Lagos')::date+1)::text`);
  const planned=await as(manager,()=>callAssign(other,[pump],a,tomorrow));
  await db.exec(`update public.shifts set business_date=(now() at time zone 'Africa/Lagos')::date-1 where id='${assignedShift}'; update public.shift_pump_allocations set business_date=(now() at time zone 'Africa/Lagos')::date-1 where shift_id='${assignedShift}';update public.shifts set business_date=(now() at time zone 'Africa/Lagos')::date where id='${planned}';update public.shift_pump_allocations set business_date=(now() at time zone 'Africa/Lagos')::date where shift_id='${planned}'`);
  await as(other,async()=>{assert.equal((await open()).waiting_reason,'previous_handover');});
  await as(manager,()=>scalar(`select public.app_cancel_shift_assignment('${planned}')`));
  await db.exec(`update public.shifts set business_date=(now() at time zone 'Africa/Lagos')::date where id='${assignedShift}';update public.shift_pump_allocations set business_date=(now() at time zone 'Africa/Lagos')::date where shift_id='${assignedShift}'`);
  const pricePlan=await as(manager,()=>callAssign(other,[unused]));
  await db.exec(`update public.fuel_prices set effective_to=now()-interval '1 hour' where station_id='${a}'`);
  await as(other,async()=>{assert.equal((await open()).waiting_reason,'pump_or_price_setup');});
  await db.exec(`update public.fuel_prices set effective_to=null where station_id='${a}'`);
  await as(manager,()=>scalar(`select public.app_cancel_shift_assignment('${pricePlan}')`));
 });
 await test('a pump is released after handover before cashier verification and the next shift locks the earlier meter',async()=>{
  await as(manager,()=>assert.rejects(()=>callAssign(other),/belongs to another|unfinished shift/i));
  const readings=[{pumpId:pump,openingReading:100,closingReading:200,pricePerLitre:1000,carriedLitres:0,carriedSalesValue:0}];
  const close=()=>scalar(`select public.app_save_assigned_closing_readings('${assignedShift}','${JSON.stringify(readings)}'::jsonb)`);
  await as(attendant,async()=>{
   await assert.rejects(()=>scalar(`select public.app_save_assigned_closing_readings('${assignedShift}','[]'::jsonb)`),/every assigned pump/i);
   assert.equal(await close(),true);
   await db.exec(`insert into public.remittances(id,shift_id,attendant_id,expected_sales_value,cash_declared,status) values('${id(120)}','${assignedShift}','${attendant}',100000,100000,'submitted')`);
  });
  assert.equal(await scalar(`select status from public.shifts where id='${assignedShift}'`),'closing_pending');
  assert.notEqual(await scalar(`select released_at from public.shift_pump_allocations where shift_id='${assignedShift}'`),null);
  const next=await as(manager,()=>callAssign(other));
  await as(other,async()=>{const result=await open();assert.equal(result.shift.id,next);assert.equal(result.pumps[0].openingReading,200);await db.exec(`update public.nozzles set latest_meter_reading=250 where id='${pump}'`);});
  await as(attendant,async()=>{
   await assert.rejects(()=>db.exec(`update public.shift_nozzle_assignments set closing_reading=210 where shift_id='${assignedShift}'`),/readings are locked/i);
   await db.exec(`update public.shift_nozzle_assignments set closing_reading=200,submitted_at=now() where shift_id='${assignedShift}'`);
   assert.equal(await close(),true);
   assert.equal(Number(await scalar(`select latest_meter_reading from public.nozzles where id='${pump}'`)),250);
   const mine=await scalar('select public.app_my_staff_records()');assert.equal(mine.shifts[0].pumps.length,1);assert.equal(mine.shifts.length,1);assert.equal(mine.shifts[0].id,id(120));
  });
  await as(other,async()=>{const own=await scalar('select public.app_my_staff_records()');assert.equal(own.shifts.length,0);});
 });
 console.log(`${passed} staff workspace database scenarios passed.`);
} catch(e) {console.error(e.stack);process.exitCode=1;} finally {await db.close();}
