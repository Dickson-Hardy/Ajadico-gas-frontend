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

 const id=n=>`20000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
 const director=id(1),manager=id(2),cashier=id(3),attendant=id(4),other=id(5),station=id(10),foreign=id(11),pump=id(20),pump2=id(21),drop=id(50),remittance=id(51);
 await db.exec(`insert into auth.users(id,email,email_confirmed_at) values('${director}','d@local.invalid',now()),('${manager}','m@local.invalid',now()),('${cashier}','c@local.invalid',now()),('${attendant}','a@local.invalid',now()),('${other}','o@local.invalid',now());
 insert into public.stations(id,code,name) values('${station}','MAIN','Main Station'),('${foreign}','OTHER','Other Station');
 insert into public.profiles(id,auth_user_id,station_id,full_name,display_name,role,pin_hash,is_active) values
 ('${director}','${director}',null,'Director','Director','director','test',true),('${manager}','${manager}','${station}','Manager','Manager','manager','test',true),('${cashier}','${cashier}','${station}','Cashier Name','Cashier','cashier','test',true),('${attendant}','${attendant}','${station}','Amina Bello','Amina','attendant','test',true),('${other}','${other}','${station}','Other Attendant','Other','attendant','test',true);
 insert into public.tanks(id,station_id,code,product_id,capacity_litres,current_dip_litres,calculated_stock_litres) select '${id(30)}','${station}','T1',id,30000,10000,10000 from public.fuel_products where code='PMS';
 insert into public.pumps(id,station_id,code) values('${id(40)}','${station}','P1');
 insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading) select '${pump}','${id(40)}','${station}',1,id,'${id(30)}','PMS Pump 1',100 from public.fuel_products where code='PMS';
 insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading) select '${pump2}','${id(40)}','${station}',2,id,'${id(30)}','PMS Pump 2',100 from public.fuel_products where code='PMS';
 insert into public.fuel_prices(station_id,product_id,price_per_litre,effective_from) select '${station}',id,1000,now()-interval '1 day' from public.fuel_products where code='PMS';`);
 async function scalar(sql){return Object.values((await db.query(sql)).rows[0])[0];}
 async function as(actor,run){await db.exec(`set role authenticated;select set_config('request.jwt.claim.sub','${actor}',false)`);try{return await run();}finally{await db.exec('reset role');}}
 const today=await scalar(`select (now() at time zone 'Africa/Lagos')::date::text`),slot=await scalar(`select case when extract(hour from now() at time zone 'Africa/Lagos')<14 then 'morning' else 'afternoon_evening' end`);
 const shift=await as(manager,()=>scalar(`select public.app_assign_shift_pumps('${station}','${attendant}',array['${pump}'::uuid,'${pump2}'::uuid],'${today}','${slot}')`));
 await as(attendant,async()=>{
  await scalar(`select public.app_open_or_resume_shift('${id(99)}','${station}')`);
  await db.exec(`insert into public.interim_cash_drops(id,shift_id,station_id,attendant_id,amount,status) values('${drop}','${shift}','MAIN','${attendant}',50000,'pending')`);
  const readings=[pump,pump2].map(p=>({pumpId:p,openingReading:100,closingReading:125,pricePerLitre:1000}));
  await scalar(`select public.app_save_assigned_closing_readings('${shift}','${JSON.stringify(readings)}'::jsonb)`);
  await db.exec(`insert into public.remittances(id,shift_id,attendant_id,expected_sales_value,cash_declared,status) values('${remittance}','${shift}','${attendant}',50000,50000,'submitted')`);
 });
 const review=(revision,count,note='')=>scalar(`select public.app_review_cash_submission('${drop}',${revision},${count},'${note}')`);
 const correct=(revision,amount,note='Count checked and corrected')=>scalar(`select public.app_correct_cash_submission('${drop}',${revision},${amount},'${note}')`);
 let passed=0;async function test(name,run){await run();console.log('PASS '+name);passed++;}
 await test('cash review shows the full attendant name and every assigned pump; own records remain private',async()=>{
  const rows=await as(cashier,()=>scalar(`select public.app_cash_submissions('${station}')`));assert.equal(rows[0].attendant_name,'Amina Bello');assert.equal(rows[0].pump_names.length,2);
  assert.equal((await as(other,()=>scalar(`select public.app_cash_submissions('${station}')`))).length,0);
  await as(cashier,()=>assert.rejects(()=>scalar(`select public.app_cash_submissions('${foreign}')`),/Not authorized/i));
 });
 await test('direct acceptance and unapproved manager review cannot bypass counting',async()=>{
  await as(cashier,()=>assert.rejects(()=>db.exec(`update public.interim_cash_drops set status='acknowledged' where id='${drop}'`),/cash count|correction action/i));
  await as(manager,()=>assert.rejects(()=>review(0,50000),/Cashier access/i));
  await as(attendant,()=>assert.rejects(()=>review(0,50000),/Not authorized/i));
 });
 await test('a mismatch is audited, remains pending and does not enter the safe',async()=>{
  await as(cashier,async()=>{await assert.rejects(()=>review(0,48000),/Explain the difference/i);assert.equal(await review(0,48000,'Counted two thousand less'),true);await assert.rejects(()=>review(1,50000),/Wait for the attendant/i);});
  const d=(await db.query(`select * from public.interim_cash_drops where id='${drop}'`)).rows[0];assert.equal(d.status,'pending');assert.equal(d.needs_correction,true);assert.equal(Number(d.amount),50000);assert.equal(Number(d.counted_amount),48000);assert.equal(await scalar(`select count(*)::int from public.interim_cash_drops where status='acknowledged'`),0);
 });
 await test('only the owner can correct a flagged unverified submission, including after handover',async()=>{
  await as(other,()=>assert.rejects(()=>correct(1,48000),/only correct your own/i));
  await as(attendant,async()=>{await assert.rejects(()=>correct(0,48000),/Refresh/i);assert.equal(await correct(1,48000),true);});
  const d=(await db.query(`select * from public.interim_cash_drops where id='${drop}'`)).rows[0];assert.equal(d.status,'pending');assert.equal(Number(d.original_amount),50000);assert.equal(Number(d.amount),48000);assert.equal(Number(d.handover_adjustment_pending),-2000);assert.equal(Number(await scalar(`select cash_declared from public.remittances where id='${remittance}'`)),50000);
  const own=await as(attendant,()=>scalar('select public.app_my_staff_records()'));assert.equal(own.cash_submissions.length,1);assert.equal(own.cash_submissions[0].review_history.length,2);
 });
 await test('a fresh matching count accepts only the corrected money and adjusts the unverified handover once',async()=>{
  await as(cashier,async()=>{assert.equal(await review(2,48000),true);await assert.rejects(()=>review(2,48000),/changed/i);});
  assert.equal(Number(await scalar(`select amount from public.interim_cash_drops where id='${drop}' and status='acknowledged'`)),48000);
  assert.equal(Number(await scalar(`select cash_declared from public.remittances where id='${remittance}'`)),48000);
  assert.equal(Number(await scalar(`select variance from public.remittances where id='${remittance}'`)),-2000);
  assert.equal(await scalar(`select count(*)::int from public.responsibility_audit where target_id='${drop}' and operation in ('CASH_FLAG','CASH_CORRECT','CASH_ACCEPT')`),3);
  assert.equal(await scalar('select count(*)::int from public.attendant_salary_adjustments'),0);
 });
 await test('accepted money and corrected handovers cannot be overwritten by a stale device',async()=>{
  await as(attendant,async()=>{await assert.rejects(()=>correct(3,50000),/not waiting/i);await assert.rejects(()=>db.exec(`update public.remittances set cash_declared=50000 where id='${remittance}'`),/Refresh the handover/i);});
 });

 const next=await as(manager,()=>scalar(`select public.app_assign_shift_pumps('${station}','${other}',array['${pump}'::uuid],'${today}','${slot}')`));
 await as(other,()=>scalar(`select public.app_open_or_resume_shift('${id(100)}','${station}')`));
 const add=async(n,amount)=>as(other,()=>db.exec(`insert into public.interim_cash_drops(id,shift_id,station_id,attendant_id,amount,status) values('${id(n)}','${next}','MAIN','${other}',${amount},'pending')`));
 const reviewOther=(n,rev,count,note='')=>scalar(`select public.app_review_cash_submission('${id(n)}',${rev},${count},'${note}')`);
 const correctOther=(n,rev,amount)=>scalar(`select public.app_correct_cash_submission('${id(n)}',${rev},${amount},'Checked the submitted amount')`);
 await test('a manager enabled as cashier can confirm a matching count without changing primary role',async()=>{
  await add(60,30000);await as(director,()=>scalar(`select public.app_set_manager_cashier_enabled('${manager}',true)`));
  await as(manager,()=>reviewOther(60,0,30000));
  assert.equal(await scalar(`select role::text from public.profiles where id='${manager}'`),'manager');assert.equal(await scalar(`select status from public.interim_cash_drops where id='${id(60)}'`),'acknowledged');
 });
 await test('excess cash also remains pending until the owner corrects and the cashier recounts',async()=>{
  await add(61,2000);await as(cashier,()=>reviewOther(61,0,2500,'Counted five hundred more'));
  assert.equal(await scalar(`select status from public.interim_cash_drops where id='${id(61)}'`),'pending');
  await as(other,()=>correctOther(61,1,2500));await as(cashier,()=>reviewOther(61,2,2500));
  assert.equal(Number(await scalar(`select original_amount from public.interim_cash_drops where id='${id(61)}'`)),2000);
  assert.equal(Number(await scalar(`select amount from public.interim_cash_drops where id='${id(61)}'`)),2500);
 });
 await test('a mistaken submission can be corrected to zero with a retained audit, without inventing safe cash',async()=>{
  await add(62,1000);await as(cashier,()=>reviewOther(62,0,0,'No physical cash was received'));
  await as(other,()=>correctOther(62,1,0));await as(cashier,()=>reviewOther(62,2,0));
  assert.equal(Number(await scalar(`select amount from public.interim_cash_drops where id='${id(62)}'`)),0);
  assert.equal(await scalar('select count(*)::int from public.attendant_salary_adjustments'),0);
  await as(attendant,()=>assert.rejects(()=>db.exec(`delete from public.responsibility_audit where target_id='${drop}'`),/permission denied/i));
 });
 console.log(`${passed} cash review database scenarios passed.`);
} catch(e){console.error(e.stack);process.exitCode=1;}finally{await db.close();}
