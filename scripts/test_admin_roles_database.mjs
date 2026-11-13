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
 await db.exec(await readFile(new URL('../supabase/migrations/20261029113139_cash_submission_count_review.sql',import.meta.url),'utf8'));


 await db.exec(await readFile(new URL('../supabase/migrations/20261103151630_admin_cash_handovers_and_salary_payments.sql',import.meta.url),'utf8'));
 console.log('PASS admin migration compiles');
 const id=n=>`30000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
 const admin=id(1), admin2=id(2), manager=id(3),cashier=id(4),staff=id(5),foreignCashier=id(6),inactive=id(7),station=id(10),otherStation=id(11);
 await db.exec(`insert into public.stations(id,code,name) values('${station}','ADMA','Branch A'),('${otherStation}','ADMB','Branch B');
 insert into auth.users(id,email,email_confirmed_at) values ${[admin,admin2,manager,cashier,staff,foreignCashier,inactive].map((v,i)=>`('${v}','roles${i}@local.invalid',now())`).join(',')};
 insert into public.profiles(id,auth_user_id,station_id,full_name,display_name,role,pin_hash,is_active,base_salary) values
 ('${admin}','${admin}',null,'Admin One','Admin One','director','test',true,0),
 ('${admin2}','${admin2}',null,'Admin Two','Admin Two','director','test',true,0),
 ('${manager}','${manager}','${station}','Manager','Manager','manager','test',true,70000),
 ('${cashier}','${cashier}','${station}','Cashier','Cashier','cashier','test',true,60000),
 ('${staff}','${staff}','${station}','Attendant','Attendant','attendant','test',true,50000),
 ('${foreignCashier}','${foreignCashier}','${otherStation}','Other cashier','Other cashier','cashier','test',true,60000),
 ('${inactive}','${inactive}',null,'Inactive admin','Inactive admin','director','test',false,0);`);
 async function scalar(sql){return Object.values((await db.query(sql)).rows[0])[0];}
 async function as(actor,run){await db.exec(`set role authenticated;select set_config('request.jwt.claim.sub','${actor}',false)`);try{return await run();}finally{await db.exec('reset role');}}
 const call=(name,p)=>scalar(`select public.${name}('${JSON.stringify(p).replaceAll("'","''")}'::jsonb)`);
 const today=await scalar(`select (now() at time zone 'Africa/Lagos')::date::text`);
 const month=today.slice(0,7)+'-01';
 const handover={id:id(100),station_id:station,recipient_id:admin,business_date:today,amount:120000,notes:'End of day cash'};
 let passed=0; async function test(name,run){await run();console.log('PASS '+name);passed++;}
 await test('only a branch manager or cashier can record cash to an active named admin',async()=>{
  await as(staff,()=>assert.rejects(()=>call('app_create_admin_cash_handover',handover),/Not authorized/i));
  await as(admin,()=>assert.rejects(()=>call('app_create_admin_cash_handover',handover),/Not authorized/i));
  await as(foreignCashier,()=>assert.rejects(()=>call('app_create_admin_cash_handover',handover),/Not authorized/i));
  await as(manager,async()=>{
   await assert.rejects(()=>call('app_create_admin_cash_handover',{...handover,recipient_id:inactive}),/active admin/i);
   await assert.rejects(()=>call('app_create_admin_cash_handover',{...handover,amount:0}),/valid cash/i);
   assert.equal(await call('app_create_admin_cash_handover',handover),handover.id);
   assert.equal(await call('app_create_admin_cash_handover',handover),handover.id);
   await assert.rejects(()=>call('app_create_admin_cash_handover',{...handover,amount:130000}),/identity conflict/i);
  });
  assert.equal(await scalar('select count(*)::int from public.branch_cash_handovers'),1);
 });
 await test('only named recipient confirms; mismatch is flagged before documented resolution',async()=>{
  const review={id:handover.id,counted_amount:119000,status:'flagged',review_note:'Count is short'};
  await as(admin2,()=>assert.rejects(()=>call('app_review_admin_cash_handover',review),/named admin/i));
  await as(admin,async()=>{
   await assert.rejects(()=>call('app_review_admin_cash_handover',{...review,status:'confirmed'}),/Flag the difference/i);
   await call('app_review_admin_cash_handover',review);
   await assert.rejects(()=>call('app_review_admin_cash_handover',{...review,status:'confirmed',review_note:''}),/Explain/i);
   await call('app_review_admin_cash_handover',{...review,status:'confirmed',review_note:'Difference investigated and accepted'});
   await call('app_review_admin_cash_handover',{...review,status:'confirmed',review_note:'Difference investigated and accepted'});
  });
  assert.equal(Number(await scalar(`select amount from public.branch_cash_handovers where id='${handover.id}'`)),120000);
  assert.equal(await scalar(`select count(*)::int from public.responsibility_audit where operation='CASH_HANDOVER_REVIEW'`),2);
 });
 await test('RLS isolates branch data and blocks direct writes',async()=>{
  await as(foreignCashier,async()=>{assert.equal(await scalar('select count(*)::int from public.branch_cash_handovers'),0);
   await assert.rejects(()=>db.exec(`update public.branch_cash_handovers set amount=1`),/permission denied/i);});
  await as(staff,async()=>{assert.equal(await scalar('select count(*)::int from public.branch_cash_handovers'),0);});
 });
 const approval={id:id(110),station_id:station,employee_id:staff,period_start:month,amount:50000,approval_note:'Monthly salary approved'};
 await test('admin approves exact net salary; cashier and manager cannot approve',async()=>{
  await as(cashier,()=>assert.rejects(()=>call('app_approve_salary_payment',approval),/Not authorized/i));
  await as(manager,()=>assert.rejects(()=>call('app_approve_salary_payment',approval),/Not authorized/i));
  await as(admin,async()=>{
   await assert.rejects(()=>call('app_approve_salary_payment',{...approval,amount:60000}),/Salary changed/i);
   assert.equal(await call('app_approve_salary_payment',approval),approval.id);
   assert.equal(await call('app_approve_salary_payment',approval),approval.id);
   await assert.rejects(()=>call('app_approve_salary_payment',{...approval,id:id(111)}),/already approved/i);
  });
 });
 const payment={id:approval.id,payment_id:id(112),payment_source:'branch_cash',payment_reference:'Salary receipt 001'};
 await test('cashier pays only an approved branch salary exactly once',async()=>{
  await as(foreignCashier,()=>assert.rejects(()=>call('app_pay_approved_salary',payment),/Not authorized/i));
  await as(manager,()=>assert.rejects(()=>call('app_pay_approved_salary',payment),/Not authorized/i));
  await as(cashier,async()=>{
   await assert.rejects(()=>call('app_pay_approved_salary',{...payment,payment_source:'admin_cash'}),/allowed payment/i);
   assert.equal(await call('app_pay_approved_salary',payment),approval.id);
   assert.equal(await call('app_pay_approved_salary',payment),approval.id);
   await assert.rejects(()=>call('app_pay_approved_salary',{...payment,payment_id:id(113)}),/already been paid/i);
  });
 });
 await test('admin can approve and pay manager salary without altering attendant settlement rules',async()=>{
  const approval2={...approval,id:id(120),employee_id:manager,amount:70000};
  await as(admin,async()=>{await call('app_approve_salary_payment',approval2);
   await call('app_pay_approved_salary',{id:approval2.id,payment_id:id(121),payment_source:'admin_cash',payment_reference:'Admin salary receipt'});});
  assert.equal(await scalar('select count(*)::int from public.salary_payment_authorizations'),2);
 });
 await test('cash leaves branch once; admin confirmation and admin-funded salary do not subtract again',async()=>{
  assert.equal(Number(await as(cashier,()=>scalar(`select public.app_branch_cash_outflows('${station}','${today}')`))),170000);
 });
 await test('admin cannot acknowledge attendant cash or enter daily dips; manager can dip',async()=>{
  await db.exec(`insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres)
   select '${id(30)}','${station}','T1',id,30000,10000,10000 from public.fuel_products where code='PMS'`);
  const dip={id:id(140),station_id:station,tank_code:'T1',physical_dip_litres:10000,dip_stick_cm:10};
  await as(admin,()=>assert.rejects(()=>call('app_record_tank_dip',dip),/Not authorized/i));
  await as(manager,()=>call('app_record_tank_dip',dip));
  await db.exec(`insert into public.interim_cash_drops(id,station_id,attendant_id,amount,status) values('${id(141)}','${station}','${staff}',1000,'pending')`);
  await as(admin,()=>assert.rejects(()=>scalar(`select public.app_review_cash_submission('${id(141)}',0,1000,'Counted')`),/Admin oversees cash/i));
 });
 await test('pending differences block salary approval and approved deductions determine the exact net pay',async()=>{
  const previous=await scalar(`select (date_trunc('month',now() at time zone 'Africa/Lagos')-interval '1 month')::date::text`);
  await db.exec(`insert into public.attendant_salary_adjustments(id,attendant_id,station_id,amount,adjustment_type,status,recorded_at) values('${id(150)}','${staff}','${station}',-5000,'shortage','Pending Review','${previous}T12:00:00Z')`);
  const entry={...approval,id:id(151),period_start:previous,amount:45000};
  await as(admin,()=>assert.rejects(()=>call('app_approve_salary_payment',entry),/pending shift differences/i));
  await db.exec(`update public.attendant_salary_adjustments set status='Salary Deduction Approved' where id='${id(150)}'`);
  await as(admin,async()=>{
   const options=await scalar(`select public.app_admin_work_options('${station}','${previous}')`);
   assert.equal(Number(options.staff.find(p=>p.id===staff).amount),45000);
   await call('app_approve_salary_payment',entry);
  });
  assert.equal(Number(await scalar(`select total_shortages_deducted from public.attendant_shortages where id='${entry.id}'`)),5000);
 });
 await test('new money tables require RLS and anonymous callers cannot execute payment RPCs',async()=>{
  assert.equal(await scalar(`select bool_and(relrowsecurity) from pg_class where oid in ('public.branch_cash_handovers'::regclass,'public.salary_payment_authorizations'::regclass)`),true);
  await db.exec('set role anon');
  try {await assert.rejects(()=>call('app_pay_approved_salary',payment),/permission denied/i);}finally{await db.exec('reset role');}
 });
 await test('safe count records include server-calculated outflows even if a stale client omits them',async()=>{
  await as(cashier,()=>db.exec(`insert into public.daily_cash_counts(station_id,cashier_id,business_date,opening_cash,expected_closing_cash,other_cash_outflows) values('${station}','${cashier}','${today}',300000,300000,0)`));
  assert.equal(Number(await scalar(`select other_cash_outflows from public.daily_cash_counts where station_id='${station}'`)),170000);
  assert.equal(Number(await scalar(`select expected_closing_cash from public.daily_cash_counts where station_id='${station}'`)),130000);
 });
 await test('cashier review and attendant correction remain available after separating admin custody',async()=>{
  await as(cashier,()=>scalar(`select public.app_review_cash_submission('${id(141)}',0,1000,'Counted in full')`));
  await db.exec(`insert into public.pumps(id,station_id,code) values('${id(40)}','${station}','P1');
   insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading)
   select '${id(20)}','${id(40)}','${station}',1,id,'${id(30)}','PMS Pump 1',100 from public.fuel_products where code='PMS';
   insert into public.fuel_prices(station_id,product_id,price_per_litre,effective_from) select '${station}',id,1000,now()-interval '1 day' from public.fuel_products where code='PMS';`);
  const slot=await scalar(`select case when extract(hour from now() at time zone 'Africa/Lagos')<14 then 'morning' else 'afternoon_evening' end`);
  const shift=await as(manager,()=>scalar(`select public.app_assign_shift_pumps('${station}','${staff}',array['${id(20)}'::uuid],'${today}','${slot}')`));
  await as(staff,async()=>{
   await scalar(`select public.app_open_or_resume_shift('${id(199)}','${station}')`);
   await db.exec(`insert into public.interim_cash_drops(id,shift_id,station_id,attendant_id,amount,status) values('${id(142)}','${shift}','${station}','${staff}',5000,'pending')`);
  });
  await as(cashier,()=>scalar(`select public.app_review_cash_submission('${id(142)}',0,4000,'Only 4000 counted')`));
  await as(staff,()=>scalar(`select public.app_correct_cash_submission('${id(142)}',1,4000,'Corrected after recount')`));
  assert.equal(Number(await scalar(`select amount from public.interim_cash_drops where id='${id(142)}'`)),4000);
 });
 await test('admin records product received without completing the manager daily dip',async()=>{
  await db.exec(`insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres)
   select '${id(32)}','${station}','T2',id,30000,10000,10000 from public.fuel_products where code='PMS'`);
  await as(admin,()=>call('app_record_fuel_delivery',{id:id(160),station_id:station,tank_code:'T2',supplier:'Example supplier',waybill_number:'WB001',dip_before:10000,dip_after:11000,stated_litres:1000,purchase_price:800}));
  assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(32)}'`)),11000);
  assert.equal(await scalar(`select last_daily_dip_at from public.tanks where id='${id(32)}'`),null);
 });
 await test('admin overrides require a reason and preserve prior decisions; settled payroll is locked',async()=>{
  await db.exec(`insert into public.attendant_salary_adjustments(id,attendant_id,station_id,amount,adjustment_type,status) values('${id(170)}','${staff}','${station}',-2000,'shortage','Pending Review')`);
  await as(admin,async()=>{
   await assert.rejects(()=>db.exec(`update public.attendant_salary_adjustments set status='Waived by Director' where id='${id(170)}'`),/Explain/i);
   await db.exec(`update public.attendant_salary_adjustments set status='Waived by Director',decision_notes='Meter correction investigated' where id='${id(170)}'`);
   await assert.rejects(()=>db.exec(`update public.attendant_salary_adjustments set status='Waived by Director',decision_notes='Try to change paid payroll' where id='${id(150)}'`),/settled payroll/i);
  });
  assert.equal(await scalar(`select decided_by from public.attendant_salary_adjustments where id='${id(170)}'`),admin);
  assert.equal(await scalar(`select details->'before'->>'status' from public.responsibility_audit where operation='SALARY_DIFFERENCE_REVIEW' and target_id='${id(170)}'`),'Pending Review');
 });
 console.log(`PASS ${passed} admin role database scenarios`);
} catch(e) {console.error(e.stack);process.exitCode=1;} finally {await db.close();}
