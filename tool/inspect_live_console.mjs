import { spawn } from 'child_process';

const edgePath = "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe";
const edge = spawn(edgePath, [
  '--headless=new',
  '--remote-debugging-port=9222',
  '--disable-gpu',
  '--no-first-run',
  '--no-default-browser-check',
  'https://ajadico-gas.pages.dev'
]);

async function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

async function run() {
  console.log('Spawned Edge, waiting 3s...');
  await sleep(3000);

  try {
    const listRes = await fetch('http://127.0.0.1:9222/json');
    const tabs = await listRes.json();
    console.log('Tabs:', tabs.map(t => ({ title: t.title, url: t.url, id: t.id })));

    const tab = tabs.find(t => t.url.includes('ajadico-gas'));
    if (!tab) {
      console.log('No tab found');
      edge.kill();
      return;
    }

    const ws = new WebSocket(tab.webSocketDebuggerUrl);
    ws.onopen = () => {
      console.log('Connected to CDP WebSocket');
      ws.send(JSON.stringify({ id: 1, method: 'Console.enable' }));
      ws.send(JSON.stringify({ id: 2, method: 'Runtime.enable' }));
      ws.send(JSON.stringify({ id: 3, method: 'Log.enable' }));
    };

    const logs = [];
    ws.onmessage = (event) => {
      const msg = JSON.parse(event.data);
      if (msg.method === 'Runtime.consoleAPICalled') {
        const text = msg.params.args.map(a => a.value || a.description || JSON.stringify(a)).join(' ');
        console.log(`[BROWSER CONSOLE ${msg.params.type}]:`, text);
        logs.push(text);
      } else if (msg.method === 'Runtime.exceptionThrown') {
        console.log('[BROWSER EXCEPTION]:', JSON.stringify(msg.params.exceptionDetails));
        logs.push(JSON.stringify(msg.params.exceptionDetails));
      }
    };

    await sleep(6000);
    console.log(`Done listening. Total logs captured: ${logs.length}`);
    ws.close();
  } catch (err) {
    console.error('CDP error:', err.message);
  } finally {
    edge.kill();
  }
}

run();
