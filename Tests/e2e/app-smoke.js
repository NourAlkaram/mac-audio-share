// Connects to a running Mac app and checks its stream.
// Usage: node app-smoke.js <code> clicks    app started with test clicks on
//        node app-smoke.js <code> tone      plays a tone with afplay and expects to receive it
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');
const [code, mode] = process.argv.slice(2);

function toneFile(seconds) {
  const rate = 48000, n = rate * seconds, b = Buffer.alloc(44 + n * 2);
  b.write('RIFF', 0); b.writeUInt32LE(36 + n * 2, 4); b.write('WAVEfmt ', 8);
  b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22);
  b.writeUInt32LE(rate, 24); b.writeUInt32LE(rate * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34);
  b.write('data', 36); b.writeUInt32LE(n * 2, 40);
  for (let i = 0; i < n; i++) b.writeInt16LE(Math.round(16000 * Math.sin(2 * Math.PI * 440 * i / rate)), 44 + i * 2);
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'tone-')), 'tone.wav');
  fs.writeFileSync(file, b);
  return file;
}

const ws = new WebSocket('ws://127.0.0.1:8730/ws');
ws.binaryType = 'arraybuffer';
const packets = [];
ws.onopen = () => {
  ws.send(JSON.stringify({ type: 'hello', code, name: 'Smoke test' }));
  if (mode === 'tone') setTimeout(() => spawn('afplay', [toneFile(3)], { stdio: 'inherit' }), 1000);
};
ws.onerror = () => { console.error('cannot connect to the app'); process.exit(1); };
ws.onmessage = e => {
  if (typeof e.data === 'string') return;
  const v = new DataView(e.data);
  packets.push({ rate: v.getUint32(0, true), frames: v.getUint32(4, true), first: v.getFloat64(8, true),
    playAt: v.getFloat64(16, true), left: new Int16Array(e.data, 24).filter((_, i) => i % 2 === 0) });
};

setTimeout(() => {
  assert(packets.length > 350, `only ${packets.length} packets in 8 s`);
  const [p0] = packets;
  // Devices can follow the timeline inaudibly while it moves by less than 0.2%. A stalled CI
  // machine may force one real jump; more than that is a bug.
  let skips = 0;
  packets.forEach((p, i) => {
    if (!i) return;
    const previous = packets[i - 1], ms = previous.frames * 1000 / p.rate;
    assert.strictEqual(p.first, previous.first + previous.frames, 'gap in the stream');
    if (Math.abs(p.playAt - previous.playAt - ms) > ms * 0.0015) skips++;
  });
  const last = packets[packets.length - 1];
  const moved = last.playAt - p0.playAt - (last.first - p0.first) * 1000 / p0.rate;
  const loud = packets.map(p => Math.max(...p.left) > 5000);
  const count = loud.filter(Boolean).length;
  console.log(`${mode}: ${packets.length} packets at ${p0.rate} Hz, timeline moved ${moved.toFixed(2)} ms with ${skips} skips, ${count} loud`);
  assert(skips <= 1, 'unsteady timeline');
  if (mode === 'clicks') {
    // A click can straddle two packets, so count where they begin.
    const clicks = loud.filter((l, i) => l && !loud[i - 1]).length;
    assert(clicks >= 7 && clicks <= 9, `expected one click per second, got ${clicks} in 8 s`);
  } else {
    assert(count > 130 && count < 170, 'expected 3 s of sound');
    const from = loud.indexOf(true);
    const samples = packets.slice(from + 25, from + 75).flatMap(p => [...p.left]);   // one second
    let cycles = 0;
    for (let i = 1; i < samples.length; i++) if (samples[i - 1] < 0 && samples[i] >= 0) cycles++;
    console.log(`tone: received ${cycles} Hz`);
    assert(Math.abs(cycles - 440) <= 2, 'the tone was distorted');
    const tail = packets.slice(loud.lastIndexOf(true) + 5);
    assert(tail.length > 50, 'the tone never stopped');
    const echo = tail.flatMap(p => [...p.left]).reduce((m, x) => Math.max(m, Math.abs(x)), 0);
    console.log(`tone: loudest sample after it stopped ${echo}`);
    assert(echo < 50, 'the app is capturing its own playback');
  }
  process.exit(0);
}, 8000);
