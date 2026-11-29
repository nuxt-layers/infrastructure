// Reuses the signed loopback S3 request implementation in tests/supporting/acceptance.mjs.
import { createHash, createHmac } from 'node:crypto';
import { request as httpRequest } from 'node:http';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const s3 = '127.0.0.1:8333';
const [operation] = process.argv.slice(2);
const config = JSON.parse(readFileSync(0, 'utf8'));
const { accessKey: access, secretKey: secret } = config.operator;
const bucket = '/' + config.bucket;
assert.match(config.bucket, /^nl-[a-z][a-z0-9-]{0,30}$/);
for (const value of [access,secret,config.consumer.accessKey,config.consumer.secretKey]) assert.match(value, /^[a-f0-9]{32,64}$/);
const hash = data => createHash('sha256').update(data).digest('hex');
const hmac = (key,data) => createHmac('sha256',key).update(data).digest();
// Explicit body framing and full response consumption; no implicit connection pooling.
function exchange(endpoint,method,path,headers={},body='') {
  return new Promise((resolve,reject)=>{
    const req=httpRequest('http://'+endpoint+path,{
      method,agent:false,headers:{...headers,...(['PUT','POST'].includes(method)?{'content-length':Buffer.byteLength(body)}:{})},
      signal:AbortSignal.timeout(30000)
    },res=>{
      const chunks=[];
      let size=0;
      res.on('data',chunk=>{size+=chunk.length;if(size>1048576){res.destroy(new Error('Response exceeds fixture limit'));return;}chunks.push(chunk);});
      res.on('error',reject);
      res.on('aborted',()=>reject(new Error('Response aborted')));
      res.on('end',()=>{
        const value=Buffer.concat(chunks).toString('utf8');
        resolve({headers:res.headers,status:res.statusCode,ok:res.statusCode>=200&&res.statusCode<300,text:async()=>value,json:async()=>JSON.parse(value)});
      });
    });
    req.on('error',reject);
    req.end(['PUT','POST'].includes(method)?body:undefined);
  }).catch(error=>{throw new Error(method+' '+path+' at '+endpoint+' failed: '+error.message,{cause:error});});
}
function encode(value){return encodeURIComponent(value).replace(/[!'()*]/g,c=>'%'+c.charCodeAt(0).toString(16).toUpperCase());}
function canonicalQuery(params){return [...params].map(([k,v])=>[encode(k),encode(v)]).sort((a,b)=>a[0]<b[0]?-1:a[0]>b[0]?1:a[1]<b[1]?-1:a[1]>b[1]?1:0).map(p=>p.join('=')).join('&');}

async function request(method,path,body='',key=secret, identity=access, extraHeaders={}) {
  const date = new Date().toISOString().replace(/[:-]|\.\d{3}/g,'');
  const day = date.slice(0,8);
  assert.ok(['PUT','POST'].includes(method)||body==='', 'Non-PUT requests must sign an empty payload');
  const payload = hash(body);
  const headers = {host:s3,'x-amz-content-sha256':payload,'x-amz-date':date,...extraHeaders};
  const signed = Object.keys(headers).sort().join(';');
  const [uri,query='']=path.split('?');
  const canonical = [method,uri,canonicalQuery(new URLSearchParams(query)),Object.keys(headers).sort().map(k=>k+':'+headers[k]+'\n').join(''),signed,payload].join('\n');
  const scope = day+'/us-east-1/s3/aws4_request';
  const signing = hmac(hmac(hmac(hmac('AWS4'+key,day),'us-east-1'),'s3'),'aws4_request');
  headers.authorization = 'AWS4-HMAC-SHA256 Credential='+identity+'/'+scope+', SignedHeaders='+signed+', Signature='+hmac(signing,['AWS4-HMAC-SHA256',date,scope,hash(canonical)].join('\n')).toString('hex');
  const response=await exchange(s3,method,path,headers,body);
  // Do not log credentials, request bodies, or provider error bodies.
  return response;
}

const scoped = (method,path,body='') => request(method,path,body,config.consumer.secretKey,config.consumer.accessKey);
async function expect(response, status, message) {
    assert.equal(response.status,status,message);
}
if (operation === 'create') {
    await expect(await request('HEAD',bucket),404,'Bucket must not already exist');
    const created = await request('PUT',bucket);
    assert.ok(created.ok,'Bucket creation failed');
} else if (operation === 'verify') {
    const probe = bucket + '/.infra-probe-' + config.probe;
    assert.match(config.probe,/^[a-f0-9]{32}$/);
    const body = 'synthetic storage credential acceptance';
    assert.ok((await scoped('GET',bucket)).ok,'Bucket list denied');
    assert.ok((await scoped('PUT',probe,body)).ok,'Scoped write denied');
    try {
        const read = await scoped('GET',probe);
        assert.ok(read.ok && await read.text()===body,'Scoped read failed');
        await expect(await exchange(s3,'GET',probe),403,'Anonymous read must be denied');
        const denied = await scoped('GET','/nl-denial-' + config.probe.slice(0,20));
        await expect(denied,403,'Unscoped bucket access must be denied');
        assert.match(await denied.text(),/<Code>AccessDenied<\/Code>/,'Expected authorisation denial');
    } finally {
        assert.ok((await scoped('DELETE',probe)).ok,'Probe cleanup failed');
    }
} else {
    throw new Error('Unsupported provisioning operation');
}
