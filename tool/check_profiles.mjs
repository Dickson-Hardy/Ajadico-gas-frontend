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

  const res = await fetch(`${SUPABASE_URL}/rest/v1/profiles?select=*`, {
    headers: {
      'apikey': SUPABASE_ANON,
      'Authorization': `Bearer ${token}`
    }
  });
  const profiles = await res.json();
  console.log('All profiles in DB:', JSON.stringify(profiles, null, 2));

  // Check auth user details for abawlor
  console.log('abawlor user:', auth.user);
}

run();
