const SUPABASE_URL = "https://haeakygzrnrjwphmhlkp.supabase.co";
const SUPABASE_ANON = "sb_publishable_SmQ1nwW78Hh6Gi3RtK956w_E-QNmFMl";

const tables = [
  'stations', 'profiles', 'tanks', 'nozzles', 'prices', 'sales',
  'credit_customers', 'expenses', 'branch_expenses', 'daily_dips',
  'fuel_deliveries', 'shift_adjustments', 'salary_adjustments',
  'interim_cash_drops', 'bank_deposits', 'cash_audits', 'pos_transactions',
  'pump_assignments'
];

async function check() {
  for (const t of tables) {
    try {
      const res = await fetch(`${SUPABASE_URL}/rest/v1/${t}?select=*&limit=1`, {
        headers: {
          'apikey': SUPABASE_ANON,
          'Authorization': `Bearer ${SUPABASE_ANON}`,
        }
      });
      const data = await res.json();
      console.log(`${t.padEnd(20)}: HTTP ${res.status} -> ${JSON.stringify(data).slice(0, 100)}`);
    } catch (e) {
      console.log(`${t.padEnd(20)}: ERR ${e.message}`);
    }
  }
}

check();
