import { createClient } from 'npm:@supabase/supabase-js@2.118.0';
import { createTabletLoginHandler } from './handler.mjs';

const url=Deno.env.get('SUPABASE_URL')!;
const admin=createClient(url,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{
  auth:{persistSession:false,autoRefreshToken:false},
});
const check = <T extends {data:unknown,error:unknown}>(result:T):T['data']=>{
  if(result.error) throw new Error('Authentication operation failed');
  return result.data;
};
Deno.serve(createTabletLoginHandler({
  serviceStatus: async()=>Boolean(url && Deno.env.get('SUPABASE_ANON_KEY') &&
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')) &&
    check(await admin.rpc('app_tablet_service_status'))===true,
  verifyPin: async(station:string,identifier:string,pin:string)=>check(await admin.rpc('app_verify_tablet_pin',{
    p_station_id:station,p_identifier:identifier,p_pin:pin,
  })),
  issueSession: async(profile:Record<string,any>)=>{
    let email=`staff-${profile.id}@ajadico.invalid`;
    if(profile.auth_user_id) {
      const data=check(await admin.auth.admin.getUserById(profile.auth_user_id));
      if(!data.user?.email) throw new Error('Staff identity unavailable');
      email=data.user.email;
    }
    const link=check(await admin.auth.admin.generateLink({type:'magiclink',email}));
    if(!link.user?.id || !link.properties?.hashed_token ||
      (profile.auth_user_id && link.user.id!==profile.auth_user_id)) throw new Error('Staff identity mismatch');
    check(await admin.rpc('app_link_tablet_identity',{p_profile_id:profile.id,p_auth_user_id:link.user.id}));
    profile.auth_user_id=link.user.id;
    const auth=createClient(url,Deno.env.get('SUPABASE_ANON_KEY')!,{auth:{persistSession:false,autoRefreshToken:false}});
    const verified=check(await auth.auth.verifyOtp({token_hash:link.properties.hashed_token,
      type:link.properties.verification_type==='signup'?'signup':'magiclink'}));
    return verified.session;
  },
}));
