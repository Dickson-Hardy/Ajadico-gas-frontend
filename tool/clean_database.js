const fs = require('fs');

const env = fs.readFileSync('.env', 'utf8').split('\n').reduce((acc, line) => {
  const [k, ...v] = line.trim().split('=');
  if (k && v.length) acc[k.trim()] = v.join('=').trim();
  return acc;
}, {});

const url = env.NEXT_PUBLIC_SUPABASE_URL;
const key = env.SUPABASE_SERVICE_ROLE_KEY;
const headers = {
  'apikey': key,
  'Authorization': 'Bearer ' + key,
  'Content-Type': 'application/json'
};

const adminAuthIds = [
  'bb0547c8-bafd-4256-8769-08e7f85288ad',
  '5f2ffa72-04e7-48c1-ae42-38f6db9a5e8d',
  'ed3458ad-0232-4647-b897-59e8d3a3b75c'
];

async function deleteAllFromTable(tableName, idCol = 'id') {
  try {
    const res = await fetch(`${url}/rest/v1/${tableName}?${idCol}=not.is.null`, {
      method: 'DELETE',
      headers: { ...headers, 'Prefer': 'return=representation' }
    });
    if (res.ok) {
      const data = await res.json();
      console.log(`[CLEARED] ${tableName}: deleted ${data.length} rows.`);
    } else {
      const err = await res.text();
      console.log(`[NOTE] ${tableName}: status ${res.status} - ${err}`);
    }
  } catch (e) {
    console.error(`Error clearing ${tableName}:`, e.message);
  }
}

async function cleanDatabase() {
  console.log('--- Starting Database Cleanup ---');

  // 1. Delete transactional records
  const childTables = [
    'shift_pos_transactions',
    'interim_cash_drops',
    'daily_cash_counts',
    'branch_expenses',
    'bank_deposits',
    'credit_customers',
    'fuel_deliveries',
    'shift_adjustments',
    'operational_policy_audit',
    'fuel_prices'
  ];

  for (const t of childTables) {
    await deleteAllFromTable(t);
  }

  // 2. Delete nozzles, pumps, tanks
  await deleteAllFromTable('nozzles');
  await deleteAllFromTable('pumps');
  await deleteAllFromTable('tanks');

  // 3. Delete non-admin profiles
  console.log('Clearing non-admin profiles...');
  const profRes = await fetch(`${url}/rest/v1/profiles?select=id,full_name,auth_user_id`, { headers });
  const profiles = await profRes.json();
  let deletedProfilesCount = 0;
  for (const p of profiles) {
    if (!adminAuthIds.includes(p.auth_user_id)) {
      const delRes = await fetch(`${url}/rest/v1/profiles?id=eq.${p.id}`, {
        method: 'DELETE',
        headers
      });
      if (delRes.ok) {
        console.log(`Deleted non-admin profile: ${p.full_name} (${p.id})`);
        deletedProfilesCount++;
      }
    }
  }
  console.log(`Deleted ${deletedProfilesCount} non-admin profiles.`);

  // 4. Delete stations
  console.log('Clearing stations...');
  await deleteAllFromTable('stations');

  // 5. Delete non-admin auth users
  console.log('Checking auth users...');
  const authRes = await fetch(`${url}/auth/v1/admin/users`, { headers });
  const authData = await authRes.json();
  for (const u of authData.users || []) {
    if (!adminAuthIds.includes(u.id)) {
      console.log(`Deleting auth user: ${u.email} (${u.id})`);
      await fetch(`${url}/auth/v1/admin/users/${u.id}`, {
        method: 'DELETE',
        headers
      });
    }
  }

  console.log('\n--- Cleanup Complete! Verifying database state: ---');
  const inspectRes = await fetch(`${url}/rest/v1/profiles?select=id,full_name,role,auth_user_id`, { headers });
  const remainingProfiles = await inspectRes.json();
  console.log('Remaining Profiles:', remainingProfiles);

  const stationsRes = await fetch(`${url}/rest/v1/stations?select=*`, { headers });
  const remainingStations = await stationsRes.json();
  console.log('Remaining Stations:', remainingStations);
}

cleanDatabase().catch(console.error);
