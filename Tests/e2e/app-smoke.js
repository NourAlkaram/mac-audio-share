// Connects to a running Mac app that was started with test clicks on, and checks its stream.
// Usage: node app-smoke.js <code>
const assert = require('assert');
const ws = new WebSocket('ws://127.0.0.1:8730/ws');
ws.binaryType = 'arraybuffer';
const packets = [];
ws.onopen = () => ws.send(JSON.stringify({ type: 'hello', code: process.argv[2], name: 'Smoke test' }));
ws.onerror = () => { console.error('cannot connect to the app'); process.exit(1); };
ws.onmessage = e => {
  if (typeof e.data === 'string') return console.log(e.data);
  const v = new DataView(e.data);
  packets.push({ rate: v.getUint32(0, true), frames: v.getUint32(4, true), first: v.getFloat64(8, true),
    playAt: v.getFloat64(16, true), peak: Math.max(...new Int16Array(e.data, 24)) });
};
setTimeout(() => {
  assert(packets.length > 350, `only ${packets.length} packets in 8 s`);
  const [p0] = packets;
  let drift = 0;
  packets.forEach((p, i) => {
    if (i) assert.strictEqual(p.first, packets[i - 1].first + p.frames, 'gap in the stream');
    drift = Math.max(drift, Math.abs(p.playAt - p0.playAt - (p.first - p0.first) * 1000 / p.rate));
  });
  const loud = packets.filter(p => p.peak > 10000).length;
  console.log(`${packets.length} packets at ${p0.rate} Hz, timeline within ${drift.toFixed(2)} ms of steady, ${loud} with clicks`);
  assert(drift < 5, 'unsteady timeline');
  assert(loud >= 7 && loud <= 10, 'expected one click per second');
  process.exit(0);
}, 8000);
