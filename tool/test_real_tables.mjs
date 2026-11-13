const SUPABASE_URL = "https://haeakygzrnrjwphmhlkp.supabase.co";
const SUPABASE_ANON = "sb_publishable_SmQ1nwW78Hh6Gi3RtK956w_E-QNmFMl";

const realTables = [
  'stations',
  'profiles',
  'tanks',
  'nozzles',
  'fuel_prices',
  'fuel_products',
  'operational_policy',
  'remittances',
  'credit_customers',
  'credit_sales',
  'credit_repayments',
  'branch_expenses',
  'daily_cash_counts',
  'shifts',
  'shift_nozzle_assignments',
  'shift_adjustments',
  'attendant_salary_adjustments',
  'attendant_shortages',
  'bank_deposits',
  'interim_cash_drops',
  'shift_pos_transactions',
  'app_notifications'
];

async function check() {
  const loginRes = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: {
      'apikey': SUPABASE_ANON,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ email: 'abawlor@gmail.com', password: 'Admin@2026' })
  });
  const auth = await loginRes.json();
  const token = auth.access_token;
  console.log('Logged in as abawlor@gmail.com, checking real tables:');

  for (const t of realTables) {
    const res = await fetch(`${SUPABASE_URL}/rest/v1/${t}?select=*&limit=1`, {
      headers: {
        'apikey': SUPABASE_ANON,
        'Authorization': `Bearer ${token}`
      }
    });
    const data = await res.json();
    const count = Array.isArray(data) ? `${data.length} row(s)` : 'ERROR';
    console.log(`${t.padEnd(30)}: HTTP ${res.status} [${count}] -> ${JSON.stringify(data).slice(0, 90)}`);
  }
}

check();
