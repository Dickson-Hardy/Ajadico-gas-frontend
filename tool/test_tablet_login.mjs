const SUPABASE_URL = "https://haeakygzrnrjwphmhlkp.supabase.co";
const SUPABASE_ANON = "sb_publishable_SmQ1nwW78Hh6Gi3RtK956w_E-QNmFMl";

async function testTabletLogin() {
  const stationId = "949d1a1e-97ac-4f54-bdc4-d16c8f7cad42";
  const body = {
    station_id: stationId,
    identifier: "07038343778",
    pin: "1234"
  };

  console.log("Calling edge function tablet-login...");
  try {
    const res = await fetch(`${SUPABASE_URL}/functions/v1/tablet-login`, {
      method: 'POST',
      headers: {
        'apikey': SUPABASE_ANON,
        'Authorization': `Bearer ${SUPABASE_ANON}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify(body)
    });
    console.log("HTTP status:", res.status);
    const data = await res.text();
    console.log("Response body:", data);
  } catch (err) {
    console.error("Error:", err.message);
  }
}

testTabletLogin();
