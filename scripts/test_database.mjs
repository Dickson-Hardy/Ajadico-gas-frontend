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
  const id = n => `00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
  const a=id(1), b=id(2), director=id(10), manager=id(11), attendant=id(12), cashier=id(13), other=id(14), inactive=id(15);
  await db.exec(`
    insert into auth.users(id,email,email_confirmed_at) values
      ('${director}','director@test.invalid',now()),('${manager}','manager@test.invalid',now()),
      ('${attendant}','attendant@test.invalid',now()),('${cashier}','cashier@test.invalid',now()),
      ('${other}','other@test.invalid',now()),('${inactive}','inactive@test.invalid',now());
    insert into public.stations(id,code,name) values ('${a}','A','Station A'),('${b}','B','Station B');
    insert into public.profiles(id,auth_user_id,station_id,full_name,display_name,role,pin_hash,is_active,base_salary) values
      ('${director}','${director}',null,'Director','Director','director','test',true,0),
      ('${manager}','${manager}','${a}','Manager','Manager','manager','test',true,0),
      ('${attendant}','${attendant}','${a}','Same Name','Same Name','attendant','test',true,50000),
      ('${cashier}','${cashier}','${a}','Cashier','Cashier','cashier','test',true,0),
      ('${other}','${other}','${b}','Same Name','Same Name','attendant','test',true,50000),
      ('${inactive}','${inactive}','${a}','Inactive','Inactive','manager','test',false,0);
    update public.profiles set cashier_enabled=true where id='${manager}';
    insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres)
      select '${id(20)}','${a}','T1',id,100000,10000,10000 from public.fuel_products where code='PMS';
    insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres)
      select '${id(21)}','${b}','T1',id,100000,20000,20000 from public.fuel_products where code='PMS';
    insert into public.pumps(id,station_id,code) values('${id(30)}','${a}','P1');
    insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name)
      select '${id(31)}','${id(30)}','${a}',1,id,'${id(20)}','Pump One' from public.fuel_products where code='PMS';
    insert into public.shifts(id,station_id,shift_type,opened_by,status) values('${id(40)}','A','morning','${attendant}','open');
    insert into public.credit_customers(id,station_id,company_name,credit_limit,outstanding_balance)
      values('${id(50)}','${a}','Credit A',100000,10000),('${id(51)}','${b}','Credit B',100000,10000);
  `);
  async function as(role, user, action) {
    await db.exec(`set role ${role}; select set_config('request.jwt.claim.sub','${user??''}',false);
      select set_config('request.headers','{"x-ajadico-station":"B","x-ajadico-station-id":"${b}"}',false);`);
    try { return await action(); } finally { await db.exec('reset role'); }
  }
  let passed=0;
  async function test(name,action){ await action(); passed++; console.log('PASS '+name); }
  async function scalar(sql){return Object.values((await db.query(sql)).rows[0])[0];}
  async function rpc(name,payload){return scalar(`select public.${name}('${JSON.stringify(payload).replaceAll("'","''")}'::jsonb)`);}
  await test('company details save, reload, update and reject invalid input without changing saved data', async()=>{
    await as('authenticated',director,async()=>{
      const saved=await scalar(`select public.configure_company_workspace('  Local Test Energy  ',null)`);
      assert.equal(saved.company_name,'Local Test Energy');
      assert.equal(saved.web_url,null);
      assert.equal(saved.updated_by,director);
      assert.ok(!Number.isNaN(Date.parse(saved.updated_at)));
      const status=await scalar('select public.company_onboarding_status()');
      assert.deepEqual(status.workspace,saved);
      assert.equal(typeof status.active_stations,'number');
      assert.equal(typeof status.policy_configured,'boolean');
      assert.equal(typeof status.infrastructure_configured,'boolean');
      assert.equal(typeof status.unlinked_staff,'number');
      assert.equal(status.tablet_authentication_available,true);
      const edited=await scalar(`select public.configure_company_workspace('Local Test Energy Updated','https://example.test/company')`);
      assert.equal(edited.web_url,'https://example.test/company');
      await assert.rejects(()=>db.query(`select public.configure_company_workspace('X',null)`),/Company name/i);
      await assert.rejects(()=>db.query(`select public.configure_company_workspace('Valid Name','http://example.test')`),/HTTPS/i);
      assert.deepEqual((await scalar('select public.company_onboarding_status()')).workspace,edited);
    });
    await as('authenticated',manager,async()=>{
      await assert.rejects(()=>db.query(`select public.configure_company_workspace('Forbidden',null)`),/director required/i);
      await assert.rejects(()=>db.query('select public.company_onboarding_status()'),/director required/i);
    });
  });
  await test('station registration returns the persisted normalized record and duplicate failure preserves counts',async()=>{
    await as('authenticated',director,async()=>{
      const before=await scalar('select public.company_onboarding_status()');
      const saved=await scalar(`select public.register_company_station('{"code":"  local-qa  ","name":"  Test Branch  ","address":"  Lagos  ","has_interlocked_tanks":true}'::jsonb)`);
      assert.equal(saved.code,'LOCAL-QA'); assert.equal(saved.name,'Test Branch');
      assert.equal(saved.address,'Lagos'); assert.equal(saved.has_interlocked_tanks,true);
      assert.match(saved.id,/^[0-9a-f-]{36}$/);
      assert.deepEqual(await scalar(`select to_jsonb(s) from public.stations s where id='${saved.id}'`),saved);
      await assert.rejects(()=>db.query(`select public.register_company_station('{"code":"LOCAL-QA","name":"Duplicate"}'::jsonb)`),/duplicate/i);
      assert.equal((await scalar('select public.company_onboarding_status()')).active_stations,before.active_stations+1);
      // Keep later branch and readiness scenarios independent of this fixture.
      await db.exec(`update public.stations set is_active=false where id='${saved.id}'`);
    });
  });
  await test('policy save/read contract preserves numeric limits, categories and revision conflicts',async()=>{
    await as('authenticated',director,async()=>{
      const saved=await scalar(`select public.configure_operational_policy(2500.50,25000.75,array['Maintenance','Transport'],0)`);
      assert.equal(Number(saved.cashier_approval_limit),2500.50);
      assert.equal(Number(saved.manager_approval_limit),25000.75);
      assert.deepEqual(saved.expense_categories,['Maintenance','Transport']); assert.equal(saved.revision,1);
      assert.deepEqual(await scalar(`select to_jsonb(p) from public.operational_policy p where id='company'`),saved);
      await assert.rejects(()=>db.query(`select public.configure_operational_policy(10,100,array['Other'],0)`),/refresh before saving/i);
      assert.equal((await scalar('select public.company_onboarding_status()')).policy_configured,true);
      const edited=await scalar(`select public.configure_operational_policy(3000,30000,array['Maintenance','Transport'],1)`);
      assert.equal(edited.revision,2);
    });
  });
  await test('anonymous forged headers cannot read or mutate profiles', async()=>{
    await as('anon',null,async()=>{
      await assert.rejects(()=>db.query('select * from public.profiles'),/permission denied/i);
      await assert.rejects(()=>db.query(`insert into public.profiles(id,role) values('${id(90)}','director')`),/permission denied/i);
    });
  });
  await test('manager stays in assigned branch despite forged headers',async()=>{
    await as('authenticated',manager,async()=>{
      assert.equal(await scalar('select count(*)::int from public.tanks'),1);
      assert.equal(await scalar("select code from public.stations"),'A');
      assert.equal((await db.query(`update public.profiles set role='director' where id='${manager}' returning id`)).rows.length,0);
    });
  });
  await test('inactive staff and null-station non-directors have no branch access',async()=>{
    await as('authenticated',inactive,async()=>assert.equal(await scalar('select count(*)::int from public.tanks'),0));
    await db.exec(`update public.profiles set station_id=null where id='${inactive}';update public.profiles set is_active=true where id='${inactive}'`);
    await as('authenticated',inactive,async()=>assert.equal(await scalar('select count(*)::int from public.tanks'),0));
  });
  await test('director retains company access and manager can create branch attendants',async()=>{
    await as('authenticated',director,async()=>assert.equal(await scalar('select count(*)::int from public.tanks'),2));
    await as('authenticated',manager,async()=>db.exec(`insert into public.profiles(id,station_id,full_name,display_name,role,pin_hash) values('${id(91)}','${a}','New Staff','New Staff','attendant','test')`));
  });
  const sale={id:id(60),customerId:id(50),pumpId:id(31),shiftId:id(40),litres:10,totalAmount:1000,vehicleReg:'TEST',driverName:'Test'};
  await test('credit sale and lost-response retry increase balance exactly once',async()=>{
    await as('authenticated',attendant,async()=>{await rpc('app_record_credit_sale',sale);await rpc('app_record_credit_sale',sale);});
    assert.equal(Number(await scalar(`select outstanding_balance from public.credit_customers where id='${id(50)}'`)),11000);
    assert.equal(await scalar('select count(*)::int from public.credit_sales'),1);
  });
  await test('conflicting sale identity and cross-branch customer are rejected',async()=>{
    await as('authenticated',attendant,async()=>{
      await assert.rejects(()=>rpc('app_record_credit_sale',{...sale,totalAmount:2000}),/identity conflict/i);
      await assert.rejects(()=>rpc('app_record_credit_sale',{...sale,id:id(61),customerId:id(51)}),/not authorized/i);
    });
  });
  const repayment={id:id(62),customerId:id(50),amount:3000,paymentMethod:'cash'};
  await test('repayment and lost-response retry decrease balance exactly once with history',async()=>{
    await as('authenticated',cashier,async()=>{await rpc('app_record_credit_repayment',repayment);await rpc('app_record_credit_repayment',repayment);});
    assert.equal(Number(await scalar(`select outstanding_balance from public.credit_customers where id='${id(50)}'`)),8000);
    assert.equal(await scalar('select count(*)::int from public.credit_repayments'),1);
  });
  await test('overpayment and attendant repayment are rejected without changing balance',async()=>{
    await as('authenticated',cashier,async()=>assert.rejects(()=>rpc('app_record_credit_repayment',{...repayment,id:id(63),amount:9000}),/exceeds/i));
    await as('authenticated',attendant,async()=>assert.rejects(()=>rpc('app_record_credit_repayment',{...repayment,id:id(64)}),/not authorized/i));
    assert.equal(Number(await scalar(`select outstanding_balance from public.credit_customers where id='${id(50)}'`)),8000);
  });
  const delivery={id:'DEL-TEST',station_id:a,tank_code:'T1',supplier:'Test',waybill_number:'TEST',stated_litres:1000,dip_before:10000,dip_after:11000,purchase_price:900};
  await test('delivery retry applies one movement only to the intended branch',async()=>{
    await as('authenticated',manager,async()=>{await rpc('app_record_fuel_delivery',delivery);await rpc('app_record_fuel_delivery',delivery);});
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(20)}'`)),11000);
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(21)}'`)),20000);
    assert.equal(await scalar('select count(*)::int from public.tank_deliveries'),1);
  });
  await test('physical dip retry never overwrites book stock',async()=>{
    const dip={id:id(65),station_id:a,tank_code:'T1',physical_dip_litres:10950,dip_stick_cm:50,book_stock_litres:1};
    await as('authenticated',manager,async()=>{await rpc('app_record_tank_dip',dip);await rpc('app_record_tank_dip',dip);});
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(20)}'`)),11000);
    assert.equal(await scalar('select count(*)::int from public.tank_dips'),1);
  });
  await test('legacy unauthenticated balance RPC is unavailable',async()=>{
    await as('anon',null,async()=>assert.rejects(()=>db.query(`select public.app_add_credit_outstanding('${id(50)}',1000)`),/permission denied/i));
    await as('authenticated',manager,async()=>assert.rejects(()=>db.query(`select public.app_add_credit_outstanding('${id(50)}',1000)`),/permission denied/i));
  });
  await test('server resumes the same attendant shift and keeps other attendants separate',async()=>{
    await as('authenticated',attendant,async()=>{
      const first=await scalar(`select public.app_open_or_resume_shift('${id(70)}','${a}')`);
      const second=await scalar(`select public.app_open_or_resume_shift('${id(71)}','${a}')`);
      assert.equal(first.shift.id,id(40));
      assert.equal(second.shift.id,id(40));
      assert.equal(first.pumps[0].id,id(31));
    });
    await db.exec(`insert into auth.users(id,email,email_confirmed_at) values('${id(92)}','new-staff@test.invalid',now());
      update public.profiles set auth_user_id='${id(92)}' where id='${id(91)}';
      update public.shifts set shift_type=case when extract(hour from now() at time zone 'Africa/Lagos')<14 then 'morning'::public.shift_type else 'afternoon_evening'::public.shift_type end where id='${id(40)}';`);
    await as('authenticated',id(92),async()=>{
      const otherShift=await scalar(`select public.app_open_or_resume_shift('${id(71)}','${a}')`);
      assert.equal(otherShift.shift.id,id(71));
      assert.equal(otherShift.shift.opened_by,id(91));
      assert.notEqual(otherShift.shift.id,id(40));
    });
  });
  await test('payroll consumes only identified period deductions and is retry-safe',async()=>{
    await db.exec(`insert into public.attendant_salary_adjustments(id,attendant_id,station_id,station,attendant_name,amount,status,recorded_at)
      values('${id(72)}','${attendant}','${a}','Station A','Same Name',-1000,'Salary Deduction Approved','2026-10-10'),
      ('${id(73)}','${other}','${b}','Station B','Same Name',-9000,'Salary Deduction Approved','2026-10-10'),
      ('${id(74)}','${attendant}','${a}','Station A','Same Name',-2000,'Salary Deduction Approved','2026-09-10');`);
    const payroll={id:'PAYROLL-TEST',attendant_id:attendant,station_id:a,month_year:'October 2026',period_start:'2026-10-01',base_salary:50000,
      total_shortages_deducted:1000,total_excesses_credited:0,adjustment_ids:[id(72)]};
    await as('authenticated',director,async()=>{
      await rpc('app_settle_payroll',payroll);await rpc('app_settle_payroll',payroll);
      await assert.rejects(()=>rpc('app_settle_payroll',{...payroll,id:'PAYROLL-DUPLICATE'}),/already settled/i);
    });
    assert.equal(Number(await scalar("select net_payable from public.attendant_shortages where id='PAYROLL-TEST'")),49000);
    assert.equal(await scalar(`select status from public.attendant_salary_adjustments where id='${id(73)}'`),'Salary Deduction Approved');
    assert.equal(await scalar(`select status from public.attendant_salary_adjustments where id='${id(74)}'`),'Salary Deduction Approved');
  });
  await test('PIN verifier is service-only and failed PIN aliases share the staff lockout',async()=>{
    await db.exec(`update public.profiles set pin_hash=encode(sha256(convert_to('2468','UTF8')),'hex') where id='${attendant}'`);
    const query=identifier=>`select public.app_verify_tablet_pin('${a}','${identifier}','0000')`;
    await as('anon',null,async()=>assert.rejects(()=>db.query(query('Same Name')),/permission denied/i));
    await as('service_role',null,async()=>{
      const good=await scalar(`select public.app_verify_tablet_pin('${a}','Same Name','2468')`);
      assert.equal(good.success,true);
      assert.equal(good.profile.id,attendant);
      for(const identifier of ['Same Name',attendant,'Same Name']) assert.equal((await scalar(query(identifier))).success,false);
      const locked=await scalar(`select public.app_verify_tablet_pin('${a}','${attendant}','2468')`);
      assert.equal(locked.success,false);
      assert.equal(locked.locked,true);
    });
  });
  await test('cashier and manager PINs preserve roles and reject other branches, inactive staff and directors',async()=>{
    await db.exec(`update public.profiles set pin_hash=encode(sha256(convert_to('00334455','UTF8')),'hex') where id in ('${manager}','${cashier}','${inactive}','${director}')`);
    await as('service_role',null,async()=>{
      for(const [staff,role] of [[manager,'manager'],[cashier,'cashier']]) {
        const result=await scalar(`select public.app_verify_tablet_pin('${a}','${staff}','00334455')`);
        assert.equal(result.success,true);
        assert.equal(result.profile.role,role);
        assert.equal(result.profile.auth_user_id,staff);
        assert.equal((await scalar(`select public.app_verify_tablet_pin('${b}','${staff}','00334455')`)).success,false);
      }
      for(const staff of [inactive,director]) assert.equal((await scalar(`select public.app_verify_tablet_pin('${a}','${staff}','00334455')`)).success,false);
    });
  });
  await test('a manager identity can be linked only by the service and never reassigned',async()=>{
    await db.exec(`update public.profiles set auth_user_id=null where id='${manager}';`);
    await as('authenticated',cashier,async()=>assert.rejects(()=>db.query(`select public.app_link_tablet_identity('${manager}','${manager}')`),/permission denied/i));
    await as('service_role',null,async()=>{
      await db.query(`select public.app_link_tablet_identity('${manager}','${manager}')`);
      await db.query(`select public.app_link_tablet_identity('${manager}','${manager}')`);
      await assert.rejects(()=>db.query(`select public.app_link_tablet_identity('${manager}','${other}')`),/identity changed/i);
    });
    await as('authenticated',manager,async()=>{
      assert.equal(await scalar('select public.authenticated_profile_id()'),manager);
      assert.equal(await scalar(`select public.app_user_can_access_station('${b}')`),false);
    });
  });
  await test('forged storage folders cannot be read across branches',async()=>{
    await db.exec(`insert into storage.objects(bucket_id,name) values('remittance-evidence','${a}/test/a.jpg'),('remittance-evidence','${b}/test/b.jpg');
      create policy legacy_public_evidence on storage.objects for select to public using(true);`);
    await as('authenticated',manager,async()=>assert.equal(await scalar('select count(*)::int from storage.objects'),1));
    await as('anon',null,async()=>assert.equal(await scalar('select count(*)::int from storage.objects'),0));
  });
  await test('direct balance writes cannot bypass atomic transaction RPCs',async()=>{
    await as('authenticated',manager,async()=>{
      await assert.rejects(()=>db.query(`update public.tanks set calculated_stock_litres=1 where id='${id(20)}'`),/permission denied/i);
      await assert.rejects(()=>db.query(`update public.credit_customers set outstanding_balance=1 where id='${id(50)}'`),/permission denied/i);
      await assert.rejects(()=>db.query(`insert into public.credit_repayments(id,customer_id,station_id,amount,payment_method,recorded_by) values('${id(95)}','${id(50)}','${a}',1,'cash','${manager}')`),/row-level security/i);
    });
  });
  await test('a cashier can verify a handover but an attendant cannot self-verify',async()=>{
    await as('authenticated',attendant,async()=>{
      await db.exec(`insert into public.remittances(id,shift_id,attendant_id,expected_sales_value,cash_declared,status)
        values('${id(80)}','${id(40)}','${attendant}',1000,1000,'submitted')`);
      for(const litres of [10,15,15]) {
        await db.exec(`update public.remittances set metered_stock='[{"tank_code":"T1","litres":${litres}}]'::jsonb where id='${id(80)}'`);
      }
      await assert.rejects(()=>db.query(`update public.remittances set status='verified' where id='${id(80)}'`),/own unverified handover/i);
    });
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(20)}'`)),10985);
    await as('authenticated',cashier,async()=>{
      assert.equal((await db.query(`update public.remittances set status='verified',verified_by='${cashier}',verified_at=now() where id='${id(80)}' returning id`)).rows.length,1);
      await assert.rejects(()=>db.query(`update public.remittances set cash_declared=2000 where id='${id(80)}'`),/cannot rewrite/i);
    });
  });
  await test('meter assignments reject pumps belonging to another branch',async()=>{
    await db.exec(`insert into public.pumps(id,station_id,code) values('${id(81)}','${b}','P1');
      insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name)
        select '${id(82)}','${id(81)}','${b}',1,id,'${id(21)}','Other Pump' from public.fuel_products where code='PMS';`);
    await as('authenticated',attendant,async()=>{
      await assert.rejects(()=>db.exec(`insert into public.shift_nozzle_assignments(shift_id,nozzle_id,attendant_id,opening_reading,price_per_litre)
        values('${id(40)}','${id(82)}','${attendant}',0,1000)`),/ownership mismatch/i);
    });
  });
  await test('cash drops and POS entries preserve ownership and permit cashier acknowledgement',async()=>{
    await as('authenticated',attendant,async()=>{
      await db.exec(`insert into public.interim_cash_drops(id,station_id,shift_id,attendant_id,amount,status)
        values('${id(86)}','A','${id(40)}','${attendant}',1000,'pending');
        insert into public.shift_pos_transactions(id,station_id,shift_id,attendant_id,amount,payment_channel)
        values('${id(87)}','A','${id(40)}','${attendant}',2000,'pos_card');`);
      await assert.rejects(()=>db.exec(`update public.interim_cash_drops set status='acknowledged' where id='${id(86)}'`),/cash custody|Cashier access/i);
    });
    await as('authenticated',cashier,async()=>{
      await db.exec(`update public.interim_cash_drops set status='acknowledged',acknowledged_by='${cashier}',acknowledged_at=now() where id='${id(86)}'`);
      await assert.rejects(()=>db.exec(`update public.interim_cash_drops set amount=5 where id='${id(86)}'`),/cannot rewrite/i);
    });
  });
  await test('cashier staff directory supplies names without credential columns',async()=>{
    await as('authenticated',cashier,async()=>{
      assert.equal(await scalar(`select display_name from public.station_staff_directory where id='${attendant}'`),'Same Name');
      assert.equal(await scalar(`select count(*)::int from public.station_staff_directory where id='${other}'`),0);
      await assert.rejects(()=>db.query('select pin_hash from public.station_staff_directory'),/does not exist/i);
    });
  });
  await test('a failed balance write rolls back the credit sale and permits a safe retry',async()=>{
    await db.exec(`update public.shifts set status='open' where id='${id(40)}';
      create function public.reject_test_balance() returns trigger language plpgsql as $$begin raise exception 'Injected balance failure'; end$$;
      create trigger reject_test_balance before update on public.credit_customers for each row execute function public.reject_test_balance();`);
    const retrySale={...sale,id:id(96)};
    await as('authenticated',attendant,async()=>assert.rejects(()=>rpc('app_record_credit_sale',retrySale),/Injected balance failure/i));
    assert.equal(await scalar(`select count(*)::int from public.credit_sales where id='${id(96)}'`),0);
    assert.equal(Number(await scalar(`select outstanding_balance from public.credit_customers where id='${id(50)}'`)),8000);
    await db.exec('drop trigger reject_test_balance on public.credit_customers; drop function public.reject_test_balance();');
    // The earlier handover closed this shift; reopening here is confined to this fixture.
    await db.exec(`update public.shifts set status='open' where id='${id(40)}'`);
    await as('authenticated',attendant,async()=>rpc('app_record_credit_sale',retrySale));
    assert.equal(Number(await scalar(`select outstanding_balance from public.credit_customers where id='${id(50)}'`)),9000);
  });
  const change={id:id(100),station_code:'A',product_code:'PMS',from_tank_code:'T1',to_tank_code:'T2',
    switch_readings:{[id(31)]:101,[id(33)]:102},from_tank_dip_litres:9000,to_tank_dip_litres:5000,notes:'Rotation'};
  await test('changeover validates every pump, updates both dips and is retry-safe',async()=>{
    await db.exec(`update public.shifts set status='closed' where status::text='open' and station_id::text in ('A','${a}');
      update public.stations set has_interlocked_tanks=true where id='${a}';
      update public.tanks set is_interlocked=true where id='${id(20)}';
      insert into public.tanks(id,station_id,code,product_id,capacity_litres,calculated_stock_litres,current_dip_litres,is_interlocked)
        select '${id(22)}','${a}','T2',id,100000,5000,5000,true from public.fuel_products where code='PMS';
      insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,display_name,latest_meter_reading)
        select '${id(33)}','${id(30)}','${a}',2,id,'${id(20)}','Pump Two',0 from public.fuel_products where code='PMS';
      update public.shifts set status='open' where id='${id(40)}';`);
    await as('authenticated',manager,async()=>{
      await assert.rejects(()=>rpc('app_record_tank_changeover',{...change,switch_readings:{[id(31)]:101}}),/every affected pump/i);
      assert.equal(await scalar(`select count(*)::int from public.tank_changeovers where id='${id(100)}'`),0);
      await rpc('app_record_tank_changeover',change);
      await rpc('app_record_tank_changeover',change);
      await assert.rejects(()=>rpc('app_record_tank_changeover',{...change,id:id(104)}),/Invalid transition pump/i);
      assert.equal(await scalar(`select count(*)::int from public.tank_changeovers where id='${id(100)}'`),1);
      assert.equal(await scalar(`select supplying_tank_id from public.nozzles where id='${id(31)}'`),id(22));
      assert.equal(Number(await scalar(`select current_dip_litres from public.tanks where id='${id(20)}'`)),9000);
      await assert.rejects(()=>rpc('app_record_tank_changeover',{...change,notes:'Different operation'}),/identity conflict/i);
    });
  });
  await test('mid-changeover write failure rolls back audit, all routes and measurements',async()=>{
    const reverse={...change,id:id(101),from_tank_code:'T2',to_tank_code:'T1',
      switch_readings:{[id(31)]:120,[id(33)]:130},from_tank_dip_litres:4500,to_tank_dip_litres:8500};
    await db.exec(`create function public.reject_test_route() returns trigger language plpgsql as $$begin
      if new.id='${id(33)}' then raise exception 'Injected route failure'; end if; return new; end$$;
      create trigger reject_test_route before update on public.nozzles for each row execute function public.reject_test_route();`);
    await as('authenticated',manager,async()=>assert.rejects(()=>rpc('app_record_tank_changeover',reverse),/Injected route failure/i));
    assert.equal(await scalar(`select count(*)::int from public.tank_changeovers where id='${id(101)}'`),0);
    assert.equal(await scalar(`select supplying_tank_id from public.nozzles where id='${id(31)}'`),id(22));
    assert.equal(Number(await scalar(`select latest_meter_reading from public.nozzles where id='${id(31)}'`)),101);
    assert.equal(Number(await scalar(`select current_dip_litres from public.tanks where id='${id(20)}'`)),9000);
    await db.exec('drop trigger reject_test_route on public.nozzles; drop function public.reject_test_route();');
    await as('authenticated',manager,async()=>rpc('app_record_tank_changeover',reverse));
    assert.equal(await scalar(`select supplying_tank_id from public.nozzles where id='${id(33)}'`),id(20));
    assert.equal(Number(await scalar(`select current_dip_litres from public.tanks where id='${id(22)}'`)),4500);
  });
  await test('server verification gates pending cash, payment evidence, adjustments and unexplained differences',async()=>{
    await db.exec(`insert into public.shifts(id,station_id,shift_type,opened_by,status,business_date) values('${id(110)}','A','afternoon_evening','${attendant}','open',current_date+1);
      insert into public.remittances(id,shift_id,attendant_id,expected_sales_value,cash_declared,pos_card_declared,status)
        values('${id(111)}','${id(110)}','${attendant}',1000,800,200,'submitted');
      insert into public.interim_cash_drops(id,station_id,shift_id,attendant_id,amount,status)
        values('${id(112)}','A','${id(110)}','${attendant}',100,'pending');`);
    const verify=()=>db.query(`update public.remittances set status='verified' where id='${id(111)}'`);
    await as('authenticated',cashier,async()=>{
      await assert.rejects(verify,/pending shift cash/i);
      await db.exec(`update public.interim_cash_drops set status='acknowledged' where id='${id(112)}'`);
      await assert.rejects(verify,/Payment evidence required/i);
    });
    await db.exec(`insert into public.remittance_evidence(remittance_id,storage_path,payment_channel)
        values('${id(111)}','storage://remittance-evidence/${a}/${attendant}/test/proof.jpg','pos_card');
      insert into public.shift_adjustments(id,shift_id,station_code,attendant_id,attendant_name,kind,category,reason,amount,evidence)
        values('${id(113)}','${id(110)}','A','${attendant}','Staff','expense','Maintenance','Test',10,'["storage://expense-receipts/test.jpg"]');`);
    await as('authenticated',cashier,async()=>assert.rejects(verify,/pending shift adjustments/i));
    await db.exec(`update public.shift_adjustments set status='rejected' where id='${id(113)}';
      update public.remittances set cash_declared=790 where id='${id(111)}';`);
    await as('authenticated',cashier,async()=>{
      await assert.rejects(verify,/Explain the shift difference/i);
      await db.exec(`update public.remittances set status='verified',cashier_notes='Shortage confirmed by recount' where id='${id(111)}'`);
    });
    assert.equal(await scalar(`select status::text from public.shifts where id='${id(110)}'`),'verified');
  });
  await test('draft cleanup can remove only own unreferenced photos and cannot delete retained evidence',async()=>{
    const own=`${a}/${attendant}/test/unused.jpg`, retained=`${a}/${attendant}/test/proof.jpg`, colleague=`${a}/${cashier}/test/unused.jpg`;
    await db.exec(`insert into storage.objects(bucket_id,name) values('remittance-evidence','${own}'),('remittance-evidence','${retained}'),('remittance-evidence','${colleague}');`);
    await as('authenticated',attendant,async()=>{
      assert.equal(await scalar(`select public.app_can_discard_evidence('remittance-evidence','${own}')`),true);
      assert.equal(await scalar(`select public.app_can_discard_evidence('remittance-evidence','${retained}')`),false);
      assert.equal(await scalar(`select public.app_can_discard_evidence('remittance-evidence','${colleague}')`),false);
      assert.equal((await db.query(`delete from storage.objects where name='${own}' returning id`)).rows.length,1);
      assert.equal((await db.query(`delete from storage.objects where name='${retained}' returning id`)).rows.length,0);
      assert.equal((await db.query(`delete from storage.objects where name='${colleague}' returning id`)).rows.length,0);
    });
  });

  await test('any product supports independent same-product groups with one supplying tank and manager-only audited switches',async()=>{
    const c=id(200), m=id(210);
    await db.exec(`select set_config('request.jwt.claim.sub','${director}',false);
      insert into public.stations(id,code,name) values('${c}','C','Connections');
      insert into auth.users(id,email,email_confirmed_at) values('${m}','group-manager@test.invalid',now());
      insert into public.profiles(id,auth_user_id,station_id,full_name,display_name,role,pin_hash,is_active)
        values('${m}','${m}','${c}','Group Manager','Group Manager','manager','test',true);
      insert into public.fuel_products(code,name) values('DPK','Kerosene') on conflict(code) do nothing;
      insert into public.tanks(id,station_id,code,product_id,capacity_litres,current_dip_litres,calculated_stock_litres)
        select x.id::uuid,'${c}',x.code,p.id,10000,5000,5000 from public.fuel_products p cross join
        (values ('${id(220)}','K1'),('${id(221)}','K2'),('${id(222)}','K3'),('${id(223)}','K4')) x(id,code) where p.code='DPK';
      insert into public.pumps(id,station_id,code) values('${id(230)}','${c}','P1'),('${id(231)}','${c}','P2');
      insert into public.nozzles(id,pump_id,station_id,nozzle_number,product_id,supplying_tank_id,latest_meter_reading,display_name)
        select x.id::uuid,x.pump::uuid,'${c}',x.num,p.id,x.tank::uuid,0,'Meter '||x.num::text from public.fuel_products p cross join
        (values ('${id(232)}','${id(230)}',101,'${id(220)}'),('${id(233)}','${id(231)}',102,'${id(221)}'),
                ('${id(234)}','${id(231)}',103,'${id(222)}')) x(id,pump,num,tank) where p.code='DPK';`);
    const west={station_code:'C',product_code:'DPK',group_name:'West',tank_codes:['K1','K2'],nozzle_ids:[id(232),id(233)],active_tank_code:'K1'};
    await as('authenticated',attendant,()=>assert.rejects(()=>rpc('app_configure_tank_supply_group',west),/authorized/i));
    await as('authenticated',manager,()=>assert.rejects(()=>rpc('app_configure_tank_supply_group',west),/authorized/i));
    await as('authenticated',m,async()=>{
      await assert.rejects(()=>rpc('app_configure_tank_supply_group',{...west,product_code:'PMS'}),/same product/i);
      await assert.rejects(()=>rpc('app_configure_tank_supply_group',{...west,nozzle_ids:[id(232)]}),/every affected pump/i);
      await rpc('app_configure_tank_supply_group',west);
      await rpc('app_configure_tank_supply_group',{...west,group_name:'East',tank_codes:['K3','K4'],nozzle_ids:[id(234)],active_tank_code:'K3'});
      const sw={id:id(270),station_code:'C',product_code:'DPK',from_tank_code:'K1',to_tank_code:'K2',
        switch_readings:{[id(232)]:10,[id(233)]:20},from_tank_dip_litres:4970,to_tank_dip_litres:5000,notes:'Switch west pumps'};
      await assert.rejects(()=>rpc('app_record_tank_changeover',{...sw,to_tank_code:'K4'}),/same product connection/i);
      await assert.rejects(()=>rpc('app_record_tank_changeover',{...sw,switch_readings:{[id(232)]:10}}),/every affected pump/i);
      await rpc('app_record_tank_changeover',sw);
      await rpc('app_record_tank_changeover',sw);
      assert.equal(await scalar(`select count(*)::int from public.tank_changeovers where id='${id(270)}'`),1);
      assert.equal(await scalar(`select count(*)::int from public.nozzles where id in ('${id(232)}','${id(233)}') and supplying_tank_id='${id(221)}'`),2);
      assert.equal(await scalar(`select supplying_tank_id from public.nozzles where id='${id(234)}'`),id(222));
      assert.equal(await scalar(`select switched_by from public.tank_changeovers where id='${id(270)}'`),m);
    });
    await as('authenticated',director,async()=>{
      await assert.rejects(()=>db.exec(`update public.nozzles set supplying_tank_id='${id(220)}' where id='${id(232)}'`),/audited/i);

    });
    await assert.rejects(()=>db.exec(`update public.tanks set supply_group='West' where id='${id(222)}'`),/only one supplying/i);
    await db.exec(`insert into public.shifts(id,station_id,shift_type,opened_by,status) values('${id(280)}','C','morning','${m}','open');`);
    await as('authenticated',m,()=>assert.rejects(()=>rpc('app_configure_tank_supply_group',{...west,active_tank_code:'K2'}),/between shifts/i));
    assert.equal(await scalar(`select count(*)::int from public.tank_connection_changes where station_id='${c}'`),2);
    await db.exec(`update public.shifts set status='closed' where id='${id(280)}'`);
    await as('authenticated',m,()=>rpc('app_configure_tank_supply_group',{station_code:'C',product_code:'DPK',group_name:'East',release:true}));
    assert.equal(await scalar(`select is_interlocked from public.tanks where id='${id(222)}'`),false);
    assert.equal(await scalar(`select supplying_tank_id from public.nozzles where id='${id(234)}'`),id(222));
  });

  await test('two switches allocate full-shift litres to the correct tanks and amendments apply only the delta',async()=>{
    const staff=id(290), shift=id(291), remittance=id(295);
    await db.exec(`insert into auth.users(id,email,email_confirmed_at) values('${staff}','stock-staff@test.invalid',now());
      insert into public.profiles(id,auth_user_id,station_id,full_name,display_name,role,pin_hash,is_active)
      values('${staff}','${staff}','${id(200)}','Stock Staff','Stock Staff','attendant','test',true);
      insert into public.shifts(id,station_id,shift_type,opened_by,status,business_date)
      values('${shift}','C','morning','${staff}','open',current_date+2);
      insert into public.shift_nozzle_assignments(shift_id,nozzle_id,attendant_id,opening_reading,price_per_litre)
      values('${shift}','${id(232)}','${staff}',10,900),('${shift}','${id(233)}','${staff}',20,900);`);
    const change={station_code:'C',product_code:'DPK',from_tank_code:'K2',to_tank_code:'K1',
      switch_readings:{[id(232)]:40,[id(233)]:60},from_tank_dip_litres:4900,to_tank_dip_litres:5000,notes:'First switch'};
    await as('authenticated',id(210),async()=>{
      await rpc('app_record_tank_changeover',{...change,id:id(292)});
      await rpc('app_record_tank_changeover',{...change,id:id(293),from_tank_code:'K1',to_tank_code:'K2',
        switch_readings:{[id(232)]:70,[id(233)]:90},notes:'Return switch'});
    });
    await as('authenticated',staff,async()=>{
      await db.exec(`update public.shift_nozzle_assignments set opening_reading=case when nozzle_id='${id(232)}' then 70 else 90 end, carried_litres=case when nozzle_id='${id(232)}' then 60 else 70 end, carried_sales_value=case when nozzle_id='${id(232)}' then 54000 else 63000 end, price_per_litre=1000, closing_reading=case when nozzle_id='${id(232)}' then 100 else 120 end where shift_id::text='${shift}';
        insert into public.remittances(id,shift_id,attendant_id,expected_sales_value,cash_declared,status,metered_stock)
        values('${remittance}','${shift}','${staff}',177000,177000,'submitted','[{"tank_code":"K2","litres":190}]');`);
    });
    const stock=await scalar(`select jsonb_object_agg(e->>'tank_code',(e->>'litres')::numeric) from public.remittances r,jsonb_array_elements(r.metered_stock) e where r.id='${remittance}'`);
    assert.deepEqual(stock,{K1:60,K2:130});
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(220)}'`)),4940);
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(221)}'`)),4870);
    await as('authenticated',staff,async()=>{
      await db.exec(`update public.shift_nozzle_assignments set closing_reading=110 where shift_id::text='${shift}' and nozzle_id='${id(232)}';
        update public.remittances set expected_sales_value=187000,cash_declared=187000,metered_stock='[{"tank_code":"K2","litres":200}]' where id='${remittance}';`);
    });
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(220)}'`)),4940);
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(221)}'`)),4860);
  });

  await test('later configuration and switches cannot reattribute an earlier handover or move its accounting period',async()=>{
    const staff=id(290), shift=id(310), remittance=id(311);
    const east={station_code:'C',product_code:'DPK',group_name:'East',tank_codes:['K3','K4'],nozzle_ids:[id(234)],active_tank_code:'K3'};
    await as('authenticated',id(210),()=>rpc('app_configure_tank_supply_group',east));
    await db.exec(`insert into public.shifts(id,station_id,shift_type,opened_by,status,business_date)
      values('${shift}','C','morning','${staff}','open',current_date+3);
      insert into public.shift_nozzle_assignments(shift_id,nozzle_id,attendant_id,opening_reading,closing_reading,price_per_litre)
      values('${shift}','${id(234)}','${staff}',0,100,900);`);
    await as('authenticated',staff,()=>db.exec(`insert into public.remittances(id,shift_id,attendant_id,expected_sales_value,cash_declared,status,metered_stock)
      values('${remittance}','${shift}','${staff}',90000,90000,'submitted','[{"tank_code":"K3","litres":100}]');`));
    const created=await scalar(`select created_at::text from public.remittances where id='${remittance}'`);
    await as('authenticated',id(210),async()=>{
      await rpc('app_configure_tank_supply_group',{...east,active_tank_code:'K4'});
      await rpc('app_record_tank_changeover',{id:id(312),station_code:'C',product_code:'DPK',from_tank_code:'K4',to_tank_code:'K3',
        switch_readings:{[id(234)]:150},from_tank_dip_litres:5000,to_tank_dip_litres:4900,notes:'Later supply period'});
    });
    await as('authenticated',staff,()=>db.exec(`update public.remittances set created_at=now()+interval '1 day',
      metered_stock='[{"tank_code":"K4","litres":100}]' where id='${remittance}';`));
    assert.equal(await scalar(`select created_at::text from public.remittances where id='${remittance}'`),created);
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(222)}'`)),4900);
    assert.equal(Number(await scalar(`select calculated_stock_litres from public.tanks where id='${id(223)}'`)),5000);
  });

  await test('director grant and revoke preserve manager identity and gate cashier writes at the backend', async()=>{
    await as('authenticated',director,async()=>{
      assert.equal(await scalar(`select public.app_set_manager_cashier_enabled('${manager}',false)`),false);
    });
    const repayment={id:id(400),customerId:id(50),amount:1,paymentMethod:'cash'};
    await as('authenticated',manager,async()=>{
      assert.equal((await scalar('select public.current_staff_profile()')).cashier_enabled,false);
      await assert.rejects(()=>rpc('app_record_credit_repayment',repayment),/Cashier access/i);
      await assert.rejects(()=>db.exec(`insert into public.bank_deposits(id,station_id,amount,bank_name,bearer_name) values('${id(401)}','${a}',1,'Bank','Bearer')`),/Cashier access/i);
      await assert.rejects(()=>db.exec(`insert into public.daily_cash_counts(id,station_id,cashier_id,business_date) values('${id(402)}','${a}','${manager}',current_date+20)`),/Cashier access/i);
      await assert.rejects(()=>scalar(`select public.app_set_manager_cashier_enabled('${manager}',true)`),/Only the director/i);
    });
    await as('authenticated',cashier,()=>assert.rejects(()=>scalar(`select public.app_set_manager_cashier_enabled('${manager}',true)`),/Only the director/i));
    await as('authenticated',director,()=>scalar(`select public.app_set_manager_cashier_enabled('${manager}',true)`));
    await as('authenticated',manager,async()=>{
      const profile=await scalar('select public.current_staff_profile()');
      assert.equal(profile.role,'manager'); assert.equal(profile.cashier_enabled,true); assert.equal(profile.station_id,a);
      await rpc('app_record_credit_repayment',repayment);
      await assert.rejects(()=>rpc('app_record_credit_repayment',{...repayment,id:id(403),customerId:id(51)}),/Not authorized/i);
    });
    await as('authenticated',director,async()=>{
      assert.equal(await scalar(`select primary_role from public.responsibility_audit where target_id='${id(400)}'`),'manager');
      assert.equal(await scalar(`select responsibility from public.responsibility_audit where target_id='${id(400)}'`),'cashier');
      await scalar(`select public.app_set_manager_cashier_enabled('${manager}',false)`);
    });
    await as('authenticated',manager,()=>assert.rejects(()=>rpc('app_record_credit_repayment',{...repayment,id:id(404)}),/Cashier access/i));
  });
  await test('daily dips keep measurement day and actor, reject replay conflicts and do not count setup or director readings', async()=>{
    await db.exec(`update public.tanks set last_daily_dip_at=null,last_dip_at=null where id='${id(20)}'`);
    assert.equal(await scalar(`select last_daily_dip_at from public.tanks where id='${id(20)}'`),null);
    const yesterday=new Date(Date.now()-86400000).toISOString();
    const dip={id:id(410),station_id:a,tank_code:'T1',physical_dip_litres:5000,dip_stick_cm:20,recorded_at:yesterday};
    await as('authenticated',manager,async()=>{await rpc('app_record_tank_dip',dip);await rpc('app_record_tank_dip',dip);});
    assert.equal(await scalar(`select recorded_by from public.tank_dips where id='${id(410)}'`),manager);
    assert.equal(await scalar(`select (last_daily_dip_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date from public.tanks where id='${id(20)}'`),false);
    await as('authenticated',director,()=>rpc('app_record_tank_dip',{...dip,id:id(411),physical_dip_litres:5100,recorded_at:new Date().toISOString()}));
    assert.equal(await scalar(`select (last_daily_dip_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date from public.tanks where id='${id(20)}'`),false);
    await as('authenticated',manager,async()=>{
      await assert.rejects(()=>rpc('app_record_tank_dip',{...dip,physical_dip_litres:5200}),/identity conflict/i);
      await assert.rejects(()=>rpc('app_record_tank_dip',{...dip,id:id(412),recorded_at:new Date(Date.now()+86400000).toISOString()}),/Invalid physical dip/i);
      await rpc('app_record_tank_dip',{...dip,id:id(413),physical_dip_litres:5300,recorded_at:new Date().toISOString()});
      await rpc('app_record_tank_dip',{...dip,id:id(414)});
      await assert.rejects(()=>db.exec(`update public.tanks set last_daily_dip_at=now() where id='${id(20)}'`),/permission denied/i);
    });
    assert.equal(Number(await scalar(`select current_dip_litres from public.tanks where id='${id(20)}'`)),5300);
    assert.equal(await scalar(`select (last_daily_dip_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date from public.tanks where id='${id(20)}'`),true);
    await as('authenticated',cashier,()=>assert.rejects(()=>rpc('app_record_tank_dip',{...dip,id:id(415)}),/Not authorized/i));
  });
  await test('cashier capability cannot be self-granted through profiles and responsibility audit is read-only', async()=>{
    await as('authenticated',manager,async()=>{
      await db.exec(`update public.profiles set cashier_enabled=true where id='${manager}'`);
      assert.equal((await scalar('select public.current_staff_profile()')).cashier_enabled,false);
      assert.equal(await scalar('select count(*)::int from public.responsibility_audit'),0);
      await assert.rejects(()=>db.exec(`insert into public.responsibility_audit(actor_id,primary_role,responsibility,target_table,target_id,operation) values('${manager}','manager','cashier','x','x','INSERT')`),/permission denied/i);
    });
  });
  console.log(`${passed} database regression scenarios passed.`);
} catch (e) {
  console.error(e.stack);
  process.exitCode=1;
} finally { await db.close(); }
