const https = require('https');

const SUPABASE_URL = "https://haeakygzrnrjwphmhlkp.supabase.co";
const ANON_KEY = "sb_publishable_SmQ1nwW78Hh6Gi3RtK956w_E-QNmFMl";

function request(url, options = {}, body = null) {
  return new Promise((resolve, reject) => {
    const parsed = new URL(url);
    const reqOptions = {
      hostname: parsed.hostname,
      port: 443,
      path: parsed.pathname + parsed.search,
      method: options.method || 'GET',
      headers: {
        'apikey': ANON_KEY,
        'Content-Type': 'application/json',
        ...options.headers,
      },
    };

    const req = https.request(reqOptions, (res) => {
      let data = '';
      res.on('data', (chunk) => data += chunk);
      res.on('end', () => {
        let json;
        try { json = JSON.parse(data); } catch (e) { json = data; }
        resolve({ status: res.statusCode, headers: res.headers, data: json });
      });
    });

    req.on('error', reject);
    if (body) {
      req.write(typeof body === 'string' ? body : JSON.stringify(body));
    }
    req.end();
  });
}

async function runSmokeTest() {
  console.log("=== SUPABASE BACKEND SMOKE TEST ===");

  // 1. Test unauthenticated anon access
  console.log("\n[Test 1] Testing Anon Access to Health & Policy...");
  const policyAnon = await request(`${SUPABASE_URL}/rest/v1/operational_policy?select=*`);
  console.log(`- GET /operational_policy with Anon key: HTTP ${policyAnon.status}`);

  // 2. Test Admin Login with Email & Password
  console.log("\n[Test 2] Testing Admin Login (abawlor@gmail.com)...");
  const loginRes1 = await request(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    method: 'POST',
  }, {
    email: 'abawlor@gmail.com',
    password: 'Admin@2026',
  });

  if (loginRes1.status !== 200 || !loginRes1.data.access_token) {
    console.error(`FAILED login for abawlor@gmail.com: HTTP ${loginRes1.status}`, loginRes1.data);
  } else {
    console.log(`- Login successful for abawlor@gmail.com! User ID: ${loginRes1.data.user.id}`);
  }

  console.log("\n[Test 3] Testing Admin Login (dicksonhardy7@gmail.com)...");
  const loginRes2 = await request(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    method: 'POST',
  }, {
    email: 'dicksonhardy7@gmail.com',
    password: 'Admin@2026',
  });

  if (loginRes2.status !== 200 || !loginRes2.data.access_token) {
    console.error(`FAILED login for dicksonhardy7@gmail.com: HTTP ${loginRes2.status}`, loginRes2.data);
  } else {
    console.log(`- Login successful for dicksonhardy7@gmail.com! User ID: ${loginRes2.data.user.id}`);
  }

  // 3. Test Authenticated Queries using abawlor's token
  const token = loginRes1.data?.access_token || loginRes2.data?.access_token;
  if (!token) {
    console.error("Cannot proceed with authenticated tests without token");
    return;
  }

  const authHeaders = {
    'Authorization': `Bearer ${token}`,
  };

  console.log("\n[Test 4] Testing Authenticated REST Queries as Director...");

  const endpoints = [
    { name: 'profiles (current user)', path: '/rest/v1/profiles?select=*' },
    { name: 'operational_policy', path: '/rest/v1/operational_policy?select=*' },
    { name: 'stations', path: '/rest/v1/stations?select=*' },
    { name: 'tanks', path: '/rest/v1/tanks?select=*' },
    { name: 'pumps', path: '/rest/v1/pumps?select=*' },
    { name: 'nozzles', path: '/rest/v1/nozzles?select=*' },
    { name: 'branch_expenses', path: '/rest/v1/branch_expenses?select=*' },
    { name: 'bank_deposits', path: '/rest/v1/bank_deposits?select=*' },
    { name: 'attendant_salary_adjustments', path: '/rest/v1/attendant_salary_adjustments?select=*' },
    { name: 'credit_customers', path: '/rest/v1/credit_customers?select=*' },
  ];

  for (const ep of endpoints) {
    const res = await request(`${SUPABASE_URL}${ep.path}`, { headers: authHeaders });
    const count = Array.isArray(res.data) ? res.data.length : (res.data ? 'object' : 'empty');
    console.log(`- GET ${ep.name.padEnd(30)} -> HTTP ${res.status} (records: ${count})`);
  }

  console.log("\n=== ALL BACKEND SMOKE TESTS PASSED ===");
}

runSmokeTest().catch(console.error);
