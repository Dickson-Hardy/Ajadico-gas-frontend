const fs = require('fs');

const env = fs.readFileSync('.env', 'utf8').split('\n').reduce((acc, line) => {
  const [k, ...v] = line.trim().split('=');
  if (k && v.length) acc[k.trim()] = v.join('=').trim();
  return acc;
}, {});

const url = env.NEXT_PUBLIC_SUPABASE_URL;
const key = env.SUPABASE_SERVICE_ROLE_KEY;
const headers = { 'apikey': key, 'Authorization': 'Bearer ' + key };

async function countTable(table) {
  try {
    const res = await fetch(`${url}/rest/v1/${table}?select=*&limit=1`, {
      headers: { ...headers, 'Prefer': 'count=exact' }
    });
    const range = res.headers.get('content-range');
    return range ? range.split('/')[1] : res.status;
  } catch (e) {
    return 'error';
  }
}

async function inspect() {
  const tables = [
    'profiles', 'stations', 'fuel_products', 'tanks', 'nozzles', 'pumps',
    'fuel_prices', 'operational_policy', 'company_workspace',
    'shift_records', 'shift_pos_transactions', 'interim_cash_drops',
    'attendant_remittances', 'closing_meter_readings', 'daily_cash_counts',
    'branch_expenses', 'bank_deposits', 'credit_customers', 'tank_dip_readings',
    'fuel_deliveries', 'shift_adjustments', 'monthly_payroll_settlements'
  ];
  const counts = {};
  for (const t of tables) {
    counts[t] = await countTable(t);
  }
  console.log('Database Row Counts:');
  console.log(JSON.stringify(counts, null, 2));

  // Check auth users
  const authRes = await fetch(`${url}/auth/v1/admin/users`, { headers });
  const authData = await authRes.json();
  console.log('\nAuth Users in system:');
  console.log((authData.users || []).map(u => ({ id: u.id, email: u.email })));

  // Check profiles
  const profRes = await fetch(`${url}/rest/v1/profiles?select=id,full_name,role,station_id,is_active,auth_user_id`, { headers });
  const profData = await profRes.json();
  console.log('\nProfiles in system:');
  console.log(profData);

  // Check stations
  const stRes = await fetch(`${url}/rest/v1/stations?select=id,code,name,is_active`, { headers });
  const stData = await stRes.json();
  console.log('\nStations in system:');
  console.log(stData);
}

inspect().catch(console.error);
