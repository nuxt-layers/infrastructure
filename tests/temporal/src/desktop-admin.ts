import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { Connection } from '@temporalio/client';
const { token, directory, namespace } = JSON.parse(readFileSync(0,'utf8'));
const read = (name: string) => readFileSync(join(directory,name));
let ready = false;
for (let i=0;i<30;i++) {
  const c = Connection.lazy({address:'127.0.0.1:7233',tls:{serverRootCACertificate:read('ca.crt'),serverNameOverride:'temporal',clientCertPair:{crt:read('client.crt'),key:read('client.key')}},metadata:{authorization:'Bearer '+token},connectTimeout:'5 seconds'});
  try {
    const describe = () => c.withDeadline(Date.now()+5000,()=>c.workflowService.describeNamespace({namespace}));
    try { await describe(); } catch (error) {
      if ((error as {code?:number}).code!==5) throw error;
      await c.withDeadline(Date.now()+5000,()=>c.workflowService.registerNamespace({namespace,workflowExecutionRetentionPeriod:{seconds:86400}}));
      await describe();
    }
    ready=true; break;
  } catch (error) {
    if (![4,5,14].includes((error as {code?:number}).code??-1)) throw new Error('Authenticated namespace operation rejected');
  } finally { await c.close(); }
  await new Promise(r=>setTimeout(r,2000));
}
if (!ready) throw new Error('Authenticated Temporal readiness timeout');
console.log('Authenticated namespace available');
