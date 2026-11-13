// Prepare a transaction for the manually managed production database.
// Never executes SQL or reads credentials. Review tmp/production-*.sql before execution.
import {readFile,writeFile,readdir} from 'node:fs/promises';
import {createHash} from 'node:crypto';
const root=new URL('../',import.meta.url);
const names=(await readdir(new URL('supabase/migrations/',root))).filter(n=>n.endsWith('.sql')).sort();
const installed=new Set(['20261013_operational_policy.sql','20261014_shift_adjustments.sql','20261015_company_onboarding.sql','20261016_named_pumps.sql']);
// The manager follow-up must replace the legacy future-dated tablet verifier last.
const pending=names.filter(n=>!installed.has(n)&&!n.endsWith('_manager_pin_sign_in.sql'));
pending.push(...names.filter(n=>n.endsWith('_manager_pin_sign_in.sql')));
const literal=s=>"'"+s.replaceAll("'","''")+"'";
let sql=`begin;
set local lock_timeout='5s';
set local statement_timeout='120s';
select pg_advisory_xact_lock(hashtext('ajadico-production-migrations'));
create temporary table deployment_before(tab text primary key,cols text[],payload jsonb) on commit drop;
create temporary table deployment_pins on commit drop as select id,
 case when pin_hash ~ '^[0-9]{4,8}$' then encode(sha256(convert_to(pin_hash,'UTF8')),'hex') else pin_hash end as expected
 from public.profiles;
do $$ declare t record; fields text[]; payload jsonb; begin
 for t in select tablename from pg_tables where schemaname='public' order by tablename loop
  select array_agg(column_name) into fields from information_schema.columns where table_schema='public' and table_name=t.tablename and not(t.tablename='profiles' and column_name in ('pin_hash','updated_at'));
  execute format('select coalesce(jsonb_agg(j order by j::text),''[]''::jsonb) from (select (select jsonb_object_agg(key,value) from jsonb_each(to_jsonb(r)) where key=any($1)) as j from public.%I r) x',t.tablename) into payload using fields;
  insert into deployment_before values(t.tablename,fields,payload);
 end loop;
end $$;
create schema if not exists deployment_history;
revoke all on schema deployment_history from public,anon,authenticated;
create table if not exists deployment_history.migrations(filename text primary key,sha256 text not null,recorded_at timestamptz not null default now(),method text not null);
revoke all on deployment_history.migrations from public,anon,authenticated;
do $$ begin if exists(select 1 from deployment_history.migrations) then raise exception 'Deployment ledger already populated; reconcile live state before preparing another deployment'; end if; end $$;
`;
for(const name of pending){
 const source=await readFile(new URL('supabase/migrations/'+name,root),'utf8');
 sql+=`\n-- Source: ${name}\n`+source.replace(/^\s*(begin|commit);\s*$/gim,'')+'\n';
}
sql+=`do $$ declare t record; payload jsonb; begin
 for t in select * from deployment_before loop
  execute format('select coalesce(jsonb_agg(j order by j::text),''[]''::jsonb) from (select (select jsonb_object_agg(key,value) from jsonb_each(to_jsonb(r)) where key=any($1)) as j from public.%I r) x',t.tab) into payload using t.cols;
  if payload is distinct from t.payload then raise exception 'Existing business data changed unexpectedly in %',t.tab; end if;
 end loop;
 if exists(select 1 from public.profiles where pin_hash ~ '^[0-9]{4,8}$') then raise exception 'Legacy PIN conversion incomplete'; end if;
 if exists(select 1 from deployment_pins b join public.profiles p using(id) where p.pin_hash is distinct from b.expected) then raise exception 'PIN preservation check failed'; end if;
 if not public.app_tablet_service_status() then raise exception 'Tablet service prerequisite missing'; end if;
end $$;\n`;
for(const name of names){
 const hash=createHash('sha256').update(await readFile(new URL('supabase/migrations/'+name,root))).digest('hex');
 sql+=`insert into deployment_history.migrations(filename,sha256,method) values(${literal(name)},${literal(hash)},${literal(installed.has(name)?'verified prior manual deployment':'transactional deployment 2026-10-23')}) on conflict(filename) do nothing;\n`;
}
sql+="notify pgrst,'reload schema';\n";
await writeFile(new URL('tmp/production-rehearsal.sql',root),sql+"rollback;\nselect 'rehearsal passed; rolled back' as result;\n");
await writeFile(new URL('tmp/production-deploy.sql',root),sql+"commit;\nselect filename,sha256,method from deployment_history.migrations order by filename;\n");
console.log(JSON.stringify({pending,previouslyInstalled:[...installed]},null,2));
