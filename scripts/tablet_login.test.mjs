import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createTabletLoginHandler} from '../supabase/functions/tablet-login/handler.mjs';
const station='00000000-0000-4000-8000-000000000001';
const profile=()=>({id:'staff',auth_user_id:'auth-staff',is_active:true,station_id:station,role:'attendant'});
const request=(override={})=>new Request('https://test.invalid/tablet-login',{method:'POST',body:JSON.stringify({station_id:station,identifier:'Staff',pin:'2468',...override})});

test('readiness requires the live service dependency check and exposes no credentials',async()=>{
  for(const [serviceStatus,expected] of [[async()=>true,200],[async()=>false,503],[async()=>{throw new Error('private failure');},503]]) {
    const handler=createTabletLoginHandler({serviceStatus,verifyPin:()=>assert.fail('Health must not verify a PIN'),issueSession:()=>assert.fail('Health must not issue a session')});
    const response=await handler(new Request('https://test.invalid/tablet-login'));
    assert.equal(response.status,expected);
    assert.deepEqual(await response.json(),{available:expected===200,contract:'tablet-login-v1'});
  }
});
test('invalid input never reaches privileged verification',async()=>{
  const handler=createTabletLoginHandler({verifyPin:()=>assert.fail('Must not verify'),issueSession:()=>assert.fail('Must not issue')});
  assert.equal((await handler(request({pin:'x'}))).status,400);
});
test('failed PIN never issues a session',async()=>{
  const handler=createTabletLoginHandler({verifyPin:async()=>({success:false}),issueSession:()=>assert.fail('Must not issue')});
  assert.equal((await handler(request())).status,401);
});
test('inactive, director and mismatched station profiles cannot obtain PIN sessions',async()=>{
  for(const override of [{is_active:false},{role:'director'},{station_id:'another-station'}]) {
    const handler=createTabletLoginHandler({verifyPin:async()=>({success:true,profile:{...profile(),...override}}),issueSession:()=>assert.fail('Must not issue')});
    assert.equal((await handler(request())).status,401);
  }
});
test('session identity mismatch is never returned to a client',async()=>{
  const handler=createTabletLoginHandler({verifyPin:async()=>({success:true,profile:profile()}),issueSession:async()=>({refresh_token:'secret',user:{id:'other'}})});
  const response=await handler(request());
  assert.equal(response.status,503);
  assert.doesNotMatch(await response.text(),/secret|other/);
});
test('valid staff receive only their refresh token without PIN or admin secrets',async()=>{
  const handler=createTabletLoginHandler({verifyPin:async()=>({success:true,profile:profile()}),issueSession:async()=>({refresh_token:'staff-refresh',user:{id:'auth-staff'}})});
  const response=await handler(request());
  assert.equal(response.status,200);
  assert.equal(response.headers.get('cache-control'),'no-store');
  assert.deepEqual(await response.json(),{refresh_token:'staff-refresh'});
});

test('cashiers and managers receive their own PIN sessions without changing their role',async()=>{
  for(const role of ['cashier','manager']) {
    const staff={...profile(),role};
    const handler=createTabletLoginHandler({verifyPin:async()=>({success:true,profile:staff}),issueSession:async verified=>{
      assert.equal(verified.role,role);
      return {refresh_token:'staff-refresh',user:{id:verified.auth_user_id}};
    }});
    const response=await handler(request());
    assert.equal(response.status,200);
    assert.deepEqual(await response.json(),{refresh_token:'staff-refresh'});
  }
});
