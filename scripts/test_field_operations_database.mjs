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
 await db.exec(await readFile(new URL('../supabase/migrations/20261202120000_manager_prices_credit_slips_dip_checks.sql',import.meta.url),'utf8'));
 await db.exec(await readFile(new URL('../supabase/migrations/20261202120000_manager_prices_credit_slips_dip_checks.sql',import.meta.url),'utf8'));
 console.log('PASS field operations migration compiles and re-applies');
 const id=n=>`40000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
 const admin=id(1),manager=id(2),cashier=id(3),staff=id(4),otherManager=id(5),station=id(10),otherStation=id(11);
 await db.exec(`insert into public.stations(id,code,name) values('${station}','FOA','Branch A'),('${otherStation}','FOB','Branch B');
 insert into auth.users(id,email,email_confirmed_at) values ${[admin,manager,cashier,staff,otherManager].map((v,i)=>`('${v}','field${i}@local.invalid',now())`).join(',')};
 insert into public.profiles(id,auth_user_id,station_id,full_name,display_name,role,pin_hash,is_active,base_salary) values
 ('${admin}','${admin}',null,'Senior Admin','Senior','director','test',true,0),
 ('${manager}','${manager}','${station}','Ada Manager','Ada','manager','test',true,70000),
 ('${cashier}','${cashier}','${station}','Cashier','Cashier','cashier','test',true,60000),
 ('${staff}','${staff}','${station}','Attendant','Attendant','attendant','test',true,50000),
 ('${otherManager}','${otherManager}','${otherStation}','Other Manager','Other','manager','test',true,70000);`);
 async function scalar(sql){return Object.values((await db.query(sql)).rows[0])[0];}
 async function as(actor,run){await db.exec(`set role authenticated;select set_config('request.jwt.claim.sub','${actor}',false)`);try{return await run();}finally{await db.exec('reset role');}}
 const call=(name,p)=>scalar(`select public.${name}('${JSON.stringify(p).replaceAll("'","''")}'::jsonb)`);
 let passed=0; async function test(name,run){await run();console.log('PASS '+name);passed++;}
 const priceRow=(rowId,st,price)=>`insert into public.fuel_prices(id,station_id,product,new_price,reason,authorized_at) values('${rowId}','${st}','PMS',${price},'Depot price changed','2020-01-01T00:00:00Z')`;

 await test('a manager changes prices only at their own station; cashiers and attendants cannot',async()=>{
  await as(manager,()=>db.exec(priceRow(id(100),station,950)));
  await as(manager,()=>assert.rejects(()=>db.exec(priceRow(id(101),otherStation,950)),/row-level security|own station/i));
  await as(cashier,()=>assert.rejects(()=>db.exec(priceRow(id(102),station,950)),/row-level security|manager or director/i));
  await as(staff,()=>assert.rejects(()=>db.exec(priceRow(id(103),station,950)),/row-level security|manager or director/i));
  await as(admin,()=>db.exec(priceRow(id(104),otherStation,960)));
 });
 await test('the server records who changed the price and starts it now, not at a client-supplied time',async()=>{
  assert.equal(await scalar(`select authorised_by from public.fuel_prices where id='${id(100)}'`),'Ada Manager (manager)');
  assert.equal(await scalar(`select authorised_by from public.fuel_prices where id='${id(104)}'`),'Senior Admin (director)');
  assert.equal(await scalar(`select effective_from>now()-interval '1 minute' from public.fuel_prices where id='${id(100)}'`),true);
  assert.equal(Number(await scalar(`select price_per_litre from public.fuel_prices where id='${id(100)}'`)),950);
 });

 const customer=id(200), relaxed=id(201);
 await test('only a director can relax the requisition slip rule for a customer',async()=>{
  await as(admin,()=>db.exec(`insert into public.credit_customers(id,station_id,company_name,credit_limit,authorised_by) values('${customer}','${station}','Fleet Ltd',500000,'Senior'),('${relaxed}','${station}','Trusted Co',500000,'Senior')`));
  assert.equal(await scalar(`select requires_requisition_slip from public.credit_customers where id='${customer}'`),true);
  await as(manager,()=>assert.rejects(()=>db.exec(`update public.credit_customers set requires_requisition_slip=false where id='${relaxed}'`),/director/i));
  await as(admin,()=>db.exec(`update public.credit_customers set requires_requisition_slip=false where id='${relaxed}'`));
  assert.equal(await scalar(`select requires_requisition_slip from public.credit_customers where id='${relaxed}'`),false);
  await as(manager,()=>db.exec(`update public.credit_customers set credit_limit=600000 where id='${relaxed}'`));
 });
 await test('credit sales need a slip photo only when the customer requires one',async()=>{
  await db.exec(`insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres)
   select '${id(30)}','${station}','T1',id,60000,43250,43250 from public.fuel_products where code='PMS';
   insert into public.pumps(id,station_id,code) values('${id(40)}','${station}','P1');
   insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading)
   select '${id(20)}','${id(40)}','${station}',1,id,'${id(30)}','PMS Pump 1',100 from public.fuel_products where code='PMS';
   insert into public.shifts(id,station_id,status) values('${id(50)}','${station}','open');`);
  const sale=(saleId,cust,slip)=>`insert into public.credit_sales(id,shift_id,customer_id,attendant_id,nozzle_id,litres,amount,signed_requisition_url) values('${saleId}','${id(50)}','${cust}','${staff}','${id(20)}',10,9500,${slip?`'${station}/${staff}/slip.jpg'`:'null'})`;
  await assert.rejects(()=>db.exec(sale(id(60),customer,false)),/requisition slip/i);
  await db.exec(sale(id(61),customer,true));
  await db.exec(sale(id(62),relaxed,false));
 });

 await test('a daily dip is checked against the previous dip and the recorded sales since then',async()=>{
  const dip=(dipId,litres,at)=>({id:dipId,station_id:station,tank_code:'T1',physical_dip_litres:litres,dip_stick_cm:150,recorded_at:at});
  const yesterday=new Date(Date.now()-86400000).toISOString();
  await as(admin,()=>assert.rejects(()=>call('app_record_tank_dip',dip(id(70),43250,yesterday)),/Not authorized/i));
  await as(manager,()=>call('app_record_tank_dip',dip(id(70),43250,yesterday)));
  assert.equal(await scalar(`select expected_litres is null from public.tank_dips where id='${id(70)}'`),true);
  // 250 litres sold and recorded through closing readings since the previous dip.
  await db.exec(`update public.tanks set calculated_stock_litres=43000 where id='${id(30)}'`);
  const now=new Date(Date.now()-120000).toISOString();
  await as(manager,()=>call('app_record_tank_dip',dip(id(71),42950,now)));
  assert.equal(Number(await scalar(`select previous_dip_litres from public.tank_dips where id='${id(71)}'`)),43250);
  assert.equal(Number(await scalar(`select expected_litres from public.tank_dips where id='${id(71)}'`)),43000);
  assert.equal(Number(await scalar(`select dip_to_dip_difference_litres from public.tank_dips where id='${id(71)}'`)),-50);
  // A delivery between dips raises the expected stock instead of looking like an excess.
  await db.exec(`update public.tanks set calculated_stock_litres=calculated_stock_litres-300+10000 where id='${id(30)}'`);
  const later=new Date(Date.now()-60000).toISOString();
  await as(manager,()=>call('app_record_tank_dip',dip(id(72),52650,later)));
  assert.equal(Number(await scalar(`select expected_litres from public.tank_dips where id='${id(72)}'`)),52650);
  assert.equal(Number(await scalar(`select dip_to_dip_difference_litres from public.tank_dips where id='${id(72)}'`)),0);
  // Retrying the same dip does not create another row.
  await as(manager,()=>call('app_record_tank_dip',dip(id(72),52650,later)));
  assert.equal(await scalar(`select count(*)::int from public.tank_dips where tank_id='${id(30)}'`),3);
 });
 console.log(`PASS ${passed} field operations database scenarios`);
} catch(e) {console.error(e.stack);process.exitCode=1;} finally {await db.close();}
