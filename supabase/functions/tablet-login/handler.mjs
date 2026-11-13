const headers = {
  'Content-Type':'application/json', 'Cache-Control':'no-store',
  'Access-Control-Allow-Origin':'*', 'Access-Control-Allow-Methods':'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type',
};
const reply=(body,status=200)=>new Response(JSON.stringify(body),{status,headers});
export function createTabletLoginHandler({verifyPin,issueSession,serviceStatus}) {
  return async request=>{
    if(request.method==='OPTIONS') return new Response(null,{status:204,headers});
    if(request.method==='GET') {
      try {
        const available=typeof serviceStatus==='function' && await serviceStatus()===true;
        return reply({available,contract:'tablet-login-v1'},available?200:503);
      } catch { return reply({available:false,contract:'tablet-login-v1'},503); }
    }
    if(request.method!=='POST') return reply({message:'Method not allowed'},405);
    try {
      const body=await request.json();
      if(typeof body.station_id!=='string' || !/^[0-9a-f-]{36}$/i.test(body.station_id) ||
        typeof body.identifier!=='string' || !body.identifier.trim() || body.identifier.length>100 ||
        typeof body.pin!=='string' || !/^\d{4,8}$/.test(body.pin)) return reply({message:'Invalid sign-in input'},400);
      const result=await verifyPin(body.station_id,body.identifier.trim(),body.pin);
      const profile=result?.profile;
      if(result?.success!==true || !profile?.id || !profile.is_active ||
        profile.station_id!==body.station_id || !['attendant','cashier','manager'].includes(profile.role))
        return reply({message:'PIN not accepted or account temporarily locked'},401);
      const session=await issueSession(profile);
      if(!session?.refresh_token || session.user?.id!==profile.auth_user_id)
        throw new Error('Session identity mismatch');
      return reply({refresh_token:session.refresh_token});
    } catch {
      // Never expose PINs, service credentials, auth links, or backend details.
      return reply({message:'Staff sign-in service unavailable'},503);
    }
  };
}
