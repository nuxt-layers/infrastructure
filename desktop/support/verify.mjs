import assert from 'node:assert/strict';
import { Resolver } from 'node:dns/promises';
import { request } from 'node:https';
import { readFileSync } from 'node:fs';

const [caPath, ...operatorHosts] = process.argv.slice(2);
if (!caPath) throw new Error('Explicit local CA required');
const ca = readFileSync(caPath);
const host = 'ingress.development.test';
const resolver = new Resolver({ timeout: 3000, tries: 1 });
resolver.setServers(['127.0.0.1:15353']);
assert.deepEqual(await resolver.resolve4(host), ['127.0.0.1']);
for (const operatorHost of operatorHosts) {
  assert.match(operatorHost, /^[a-z][a-z0-9-]+\.development\.test$/);
  assert.deepEqual(await resolver.resolve4(operatorHost), ['127.0.0.1']);
}
await assert.rejects(() => resolver.resolve4('unregistered.development.test'), e => e.code === 'ENOTFOUND');
await assert.rejects(() => resolver.resolve4('example.org'), e => e.code === 'EREFUSED');
function query(servername, requestHost, trust = ca) {
  return new Promise((resolve, reject) => {
    const req = request({hostname:'127.0.0.1',port:443,path:'/health',servername,ca:trust,headers:{host:requestHost},agent:false,timeout:5000,rejectUnauthorized:true}, res => {
      res.resume(); res.on('end', () => resolve(res.statusCode));
    });
    req.on('error', reject);
    req.on('timeout', () => req.destroy(new Error('Inconclusive TLS timeout')));
    req.end();
  });
}
// Compose running status does not guarantee the asynchronous file provider has loaded.
let ready = false;
for (let attempt = 0; attempt < 10; attempt++) {
  try {
    assert.equal(await query(host,host),200);
    ready = true;
    break;
  } catch (error) {
    if (attempt === 9) throw error;
    await new Promise(resolve => setTimeout(resolve, 1000));
  }
}
assert.ok(ready);

assert.ok([404,421].includes(await query(host,'unregistered.development.test')));
await assert.rejects(() => query('unregistered.development.test','unregistered.development.test'),e => /TLS|SSL|CERT|ECONNRESET|EPROTO/.test(e.code ?? ''));
console.log('PASS: exact local DNS, unknown/out-of-zone refusal, trusted TLS and unknown-host rejection.');
