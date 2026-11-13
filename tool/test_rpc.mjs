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

  console.log('Testing RPC app_company_station_overview:');
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/app_company_station_overview`, {
    method: 'POST',
    headers: {
      'apikey': SUPABASE_ANON,
      'Authorization': `Bearer ${token}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({})
  });
  console.log('Status:', res.status);
  const data = await res.json();
  console.log('Data:', JSON.stringify(data, null, 2));
}

run();
