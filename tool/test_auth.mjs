const SUPABASE_URL = "https://haeakygzrnrjwphmhlkp.supabase.co";
const SUPABASE_ANON = "sb_publishable_SmQ1nwW78Hh6Gi3RtK956w_E-QNmFMl";

async function testSignIn(email, password) {
  try {
    const res = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: {
        'apikey': SUPABASE_ANON,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ email, password })
    });
    const data = await res.json();
    console.log(`SignIn ${email}: HTTP ${res.status}`);
    if (res.status === 200) {
      console.log('User ID:', data.user?.id);
      console.log('Access token preview:', data.access_token?.slice(0, 30) + '...');
      return data.access_token;
    } else {
      console.log('Error:', data);
      return null;
    }
  } catch (err) {
    console.error('Fetch error:', err.message);
  }
}

async function run() {
  const token = await testSignIn('abawlor@gmail.com', 'Admin@2026');
  if (token) {
    console.log('\nTesting queries WITH AUTH TOKEN...');
    for (const t of ['stations', 'profiles', 'tanks', 'nozzles', 'prices', 'sales']) {
      const res = await fetch(`${SUPABASE_URL}/rest/v1/${t}?select=*&limit=1`, {
        headers: {
          'apikey': SUPABASE_ANON,
          'Authorization': `Bearer ${token}`
        }
      });
      const data = await res.json();
      console.log(`${t.padEnd(15)}: HTTP ${res.status} -> ${JSON.stringify(data).slice(0, 100)}`);
    }
  }

  console.log('\nTesting dicksonhardy7@gmail.com:');
  await testSignIn('dicksonhardy7@gmail.com', 'Admin@2026');
}

run();
