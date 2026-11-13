const SUPABASE_URL = "https://haeakygzrnrjwphmhlkp.supabase.co";
const SUPABASE_ANON = "sb_publishable_SmQ1nwW78Hh6Gi3RtK956w_E-QNmFMl";

async function testAttendantSession() {
  const loginRes = await fetch(`${SUPABASE_URL}/functions/v1/tablet-login`, {
    method: 'POST',
    headers: {
      'apikey': SUPABASE_ANON,
      'Authorization': `Bearer ${SUPABASE_ANON}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      station_id: '949d1a1e-97ac-4f54-bdc4-d16c8f7cad42',
      identifier: '07038343778',
      pin: '3577'
    })
  });
  const data = await loginRes.json();
  console.log('tablet-login response:', data);

  // Exchange refresh token for session
  const tokenRes = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=refresh_token`, {
    method: 'POST',
    headers: {
      'apikey': SUPABASE_ANON,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({ refresh_token: data.refresh_token })
  });
  const session = await tokenRes.json();
  console.log('session access_token:', session.access_token ? 'OK' : session);

  if (session.access_token) {
    const profileRes = await fetch(`${SUPABASE_URL}/rest/v1/rpc/current_staff_profile`, {
      method: 'POST',
      headers: {
        'apikey': SUPABASE_ANON,
        'Authorization': `Bearer ${session.access_token}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({})
    });
    console.log('current_staff_profile status:', profileRes.status);
    const profile = await profileRes.json();
    console.log('current_staff_profile data:', profile);
  }
}

testAttendantSession();
