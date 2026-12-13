// Inspect rendered Compose JSON supplied on stdin; never print secrets.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const runtime=JSON.parse(readFileSync(new URL('./application-runtime.json',import.meta.url),'utf8'));
let input='';
for await(const chunk of process.stdin){input+=chunk;if(input.length>2_000_000)throw Error('Config too large');}
const c=JSON.parse(input);
assert.ok(c.services&&Object.keys(c.services).length);
for(const [name,s] of Object.entries(c.services)){
  assert.match(s.image??'',/@sha256:[0-9a-f]{64}$/,'Immutable image required: '+name);
  assert.ok(!s.build&&!s.privileged&&!s.network_mode&&!s.pid&&!s.ipc,'Unsafe service configuration: '+name);
  assert.ok(!s.ports?.length,'Database/support service must not publish ports: '+name);
  assert.ok(Number(s.mem_limit)>0&&Number(s.cpus)>0&&Number(s.pids_limit)>0,'Resource budget missing: '+name);
  assert.ok(s.logging?.driver==='json-file'&&s.logging.options?.['max-size']&&s.logging.options?.['max-file'],'Bounded logging required: '+name);
  for(const n of Object.keys(s.networks??{}))assert.equal(c.networks?.[n]?.internal,true,'Network not private: '+n);
  assert.ok(Object.keys(s.networks??{}).length,'Network missing: '+name);
  for(const v of s.volumes??[])assert.ok(v.type==='volume'&&!String(v.target).includes('docker.sock'),'Only named storage permitted: '+name);
  for(const k of Object.keys(s.environment??{}))if(/PASSWORD|SECRET|TOKEN|PRIVATE_KEY/i.test(k))assert.ok(k.endsWith('_FILE')&&String(s.environment[k]).startsWith('/run/secrets/'),'Inline secret prohibited: '+name+'/'+k);
}
const app=c.services[runtime.service];
if(app){
  assert.equal(app.restart,runtime.restart,'Unexpected application DB restart policy');
  const archived=app.command?.includes('archive_mode=on');
  assert.deepEqual(app.command,archived?[...runtime.command,...runtime.archiveCommand]:runtime.command,'Application DB runtime differs from shared profile');
  assert.ok(app.volumes?.some(v=>v.type==='volume'&&v.target===runtime.dataMount&&!v.read_only),'Application data volume required');
  if(archived){
    const backup=app.volumes?.filter(v=>v.target===runtime.backupMount)??[];
    assert.equal(backup.length,1,'One backup repository required');
    assert.ok(backup[0].type==='volume'&&!backup[0].read_only&&c.volumes?.[backup[0].source]?.external===true,'External backup repository required');
    assert.ok(app.secrets?.some(s=>s.target==='backrest_password'),'Protected backup cipher secret required');
  }
}
const workflow=c.services.temporal;
if(workflow){
  const database=c.services['postgres-temporal'];
  const jwks=c.services.jwks;
  assert.ok(database&&jwks,'Complete private workflow profile required');
  assert.match(workflow.image,/^temporalio\/server:1\.32\.3@sha256:[0-9a-f]{64}$/);
  assert.match(jwks.image,/^nginx:1\.30\.9-alpine@sha256:[0-9a-f]{64}$/);
  assert.equal(workflow.environment?.TEMPORAL_TLS_REQUIRE_CLIENT_AUTH,'true');
  assert.equal(workflow.environment?.TEMPORAL_AUTH_AUTHORIZER,'default');
  assert.equal(workflow.environment?.TEMPORAL_AUTH_CLAIM_MAPPER,'default');
  assert.equal(workflow.environment?.POSTGRES_USER,'temporal_execution');
  assert.equal(workflow.environment?.VISIBILITY_POSTGRES_USER,'temporal_visibility_runtime');
  assert.ok(!workflow.environment?.POSTGRES_PWD&&!workflow.environment?.VISIBILITY_POSTGRES_PWD);
  assert.deepEqual(Object.keys(database.networks).sort(),['workflow_persistence']);
  assert.deepEqual(Object.keys(jwks.networks).sort(),['workflow_security']);
  assert.deepEqual(Object.keys(workflow.networks).sort(),['workflow_client','workflow_persistence','workflow_security']);
  assert.ok(database.command?.includes('archive_mode=on'),'Workflow archive required');
  const backup=database.volumes?.filter(v=>v.target==='/backup')??[];
  assert.equal(backup.length,1);
  assert.equal(c.volumes?.[backup[0].source]?.external,true);
  assert.ok(!app?.volumes?.some(v=>v.source===backup[0].source || (v.target==='/backup'&&c.volumes?.[v.source]?.name===c.volumes?.[backup[0].source]?.name)),'Independent workflow repository required');
  assert.ok(workflow.profiles?.includes('workflow'),'Explicit workflow activation required');
  assert.ok(!workflow.secrets?.some(s=>s.source==='temporal_migration'),'Migration identity must not reach runtime');
  if(c.services['temporal-migrate']){
    assert.match(c.services['temporal-migrate'].image,/^temporalio\/admin-tools:1\.32\.3@sha256:[0-9a-f]{64}$/);
    assert.ok(c.services['temporal-migrate'].profiles?.includes('migration'));
  }
}
console.log('PASS: rendered private infrastructure manifest policy (static only)');
