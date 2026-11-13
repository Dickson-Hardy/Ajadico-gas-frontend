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

async function updateUserPassword(userId, password) {
  const res = await fetch(`${url}/auth/v1/admin/users/${userId}`, {
    method: 'PUT',
    headers,
    body: JSON.stringify({
      password: password,
      email_confirm: true
    })
  });
  const data = await res.json();
  if (data.id) {
    console.log('Successfully updated password for:', data.id, data.email);
  } else {
    console.error('Failed to update user:', data);
  }
  return data;
}

async function createAdminUser(email, password, fullName) {
  const listRes = await fetch(`${url}/auth/v1/admin/users`, { headers });
  const list = await listRes.json();
  let user = (list.users || []).find(u => u.email.toLowerCase() === email.toLowerCase());
  
  if (!user) {
    console.log('Creating auth user for:', email);
    const createRes = await fetch(`${url}/auth/v1/admin/users`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        email: email,
        password: password,
        email_confirm: true,
        user_metadata: { full_name: fullName }
      })
    });
    user = await createRes.json();
    console.log('Created auth user:', user.id, user.email);
  } else {
    console.log('User already exists, updating password:', user.id, user.email);
    await updateUserPassword(user.id, password);
  }

  // Check profile
  const profRes = await fetch(`${url}/rest/v1/profiles?auth_user_id=eq.${user.id}`, { headers });
  const profiles = await profRes.json();
  if (!profiles || profiles.length === 0) {
    console.log('Creating profile for auth user:', user.id);
    const crypto = require('crypto');
    const pinHash = crypto.createHash('sha256').update('1234').digest('hex');
    const newProfRes = await fetch(`${url}/rest/v1/profiles`, {
      method: 'POST',
      headers: { ...headers, 'Prefer': 'return=representation' },
      body: JSON.stringify({
        full_name: fullName,
        display_name: fullName.split(' ')[0],
        role: 'director',
        pin_hash: pinHash,
        is_active: true,
        auth_user_id: user.id
      })
    });
    const createdProfile = await newProfRes.json();
    console.log('Profile created:', createdProfile);
  } else {
    console.log('Profile already exists for:', user.id, profiles[0].full_name, profiles[0].role);
  }
}

async function verifyLoginWithPassword(email, password) {
  console.log(`\nTesting client signInWithPassword for: ${email}`);
  const anonKey = env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  const res = await fetch(`${url}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: {
      'apikey': anonKey,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      email: email,
      password: password
    })
  });
  const data = await res.json();
  if (data.access_token) {
    console.log(`[PASS] Login succeeded for ${email}! User id: ${data.user.id}`);
    
    // Now verify current_staff_profile RPC using user's access token
    const rpcRes = await fetch(`${url}/rest/v1/rpc/current_staff_profile`, {
      method: 'POST',
      headers: {
        'apikey': anonKey,
        'Authorization': `Bearer ${data.access_token}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({})
    });
    const profile = await rpcRes.json();
    console.log(`[PASS] current_staff_profile returned:`, profile);
  } else {
    console.error(`[FAIL] Login failed for ${email}:`, data);
  }
}

async function run() {
  const password = 'Admin@2026';
  
  // 1. Update dicksonhardy7@gmail.com
  console.log('--- 1. dicksonhardy7@gmail.com ---');
  await updateUserPassword('5f2ffa72-04e7-48c1-ae42-38f6db9a5e8d', password);

  // 2. Update abawulor@gmail.com
  console.log('\n--- 2. abawulor@gmail.com ---');
  await updateUserPassword('ed3458ad-0232-4647-b897-59e8d3a3b75c', password);

  // 3. Ensure abawlor@gmail.com (spelled without 'u')
  console.log('\n--- 3. abawlor@gmail.com ---');
  await createAdminUser('abawlor@gmail.com', password, 'Abawulor Admin');

  // 4. Verify logins and staff profiles
  console.log('\n--- Verification ---');
  await verifyLoginWithPassword('dicksonhardy7@gmail.com', password);
  await verifyLoginWithPassword('abawulor@gmail.com', password);
  await verifyLoginWithPassword('abawlor@gmail.com', password);

  console.log('\nAll done!');
}

run().catch(console.error);
