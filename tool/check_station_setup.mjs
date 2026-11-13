const SUPABASE_URL = "https://haeakygzrnrjwphmhlkp.supabase.co";
const SUPABASE_ANON = "sb_publishable_SmQ1nwW78Hh6Gi3RtK956w_E-QNmFMl";

async function run() {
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

  for (const t of ['stations', 'tanks', 'nozzles', 'fuel_prices', 'operational_policy']) {
    const res = await fetch(`${SUPABASE_URL}/rest/v1/${t}?select=*`, {
      headers: {
        'apikey': SUPABASE_ANON,
        'Authorization': `Bearer ${token}`
      }
    });
    const rows = await res.json();
    console.log(`\n=== Table ${t} (${rows.length} rows) ===`);
    console.log(JSON.stringify(rows, null, 2));
  }
}

run();
