// Plays the click track in several real browsers and measures when each click comes out.
// Usage: node sync.test.js <path to audioshare-dev, or a command that runs it>
// Needs Playwright with Chromium.
const { spawn } = require('child_process');
const net = require('net');
const assert = require('assert');
const { chromium } = require('playwright');

const PORT = 8790, JITTER_PORT = 8791, DELAY = 400, DRIFT = 200;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const median = a => a.slice().sort((x, y) => x - y)[a.length >> 1];

function startServer() {
  const command = process.argv.slice(2);
  const child = spawn(command[0], [...command.slice(1), 'TEST22', PORT, DELAY, DRIFT], { stdio: ['ignore', 'pipe', 'inherit'] });
  return new Promise((resolve, reject) => {
    child.on('exit', c => reject(new Error(`server exited (${c})`)));
    child.stdout.on('data', d => {
      const m = /origin ([\d.]+)/.exec(d);
      if (m) resolve({ child, origin: +m[1] });
    });
  });
}

// TCP proxy that behaves like busy Wi-Fi: usually a few ms, with frequent stalls of up to 150 ms.
// A delay that is always longer in one direction can't be detected by any clock sync that
// only has this connection to go on, so that is deliberately not simulated.
function jitterProxy() {
  const pipe = (from, to) => {
    const queue = [];   // a single timer, so data can't overtake data
    let last = 0;
    const flush = () => {
      while (queue.length && queue[0].due <= Date.now()) { const { data } = queue.shift(); if (to.writable) to.write(data); }
      if (queue.length) setTimeout(flush, Math.ceil(queue[0].due - Date.now()));
    };
    from.on('data', data => {
      last = Math.max(last, Date.now() + Math.random() * (Math.random() < 0.05 ? 150 : 4));
      queue.push({ data, due: last });
      if (queue.length === 1) setTimeout(flush, Math.ceil(last - Date.now()));
    });
    from.on('close', () => to.destroy());
    from.on('error', () => to.destroy());
  };
  return net.createServer(client => {
    const upstream = net.connect(PORT, '127.0.0.1');
    client.setNoDelay(true); upstream.setNoDelay(true);
    pipe(client, upstream); pipe(upstream, client);
  }).listen(JITTER_PORT);
}

// Runs in the page: records the time each click reaches the audio output.
function recorder() {
  const worklet = `registerProcessor('onsets', class extends AudioWorkletProcessor {
    quiet = 0;
    process([input]) {
      const x = input[0]; if (!x) return true;
      for (let i = 0; i < x.length; i++) {
        if (Math.abs(x[i]) > 0.2) { if (this.quiet > sampleRate / 2) this.port.postMessage(currentTime + i / sampleRate); this.quiet = 0; }
        else this.quiet++;
      }
      return true;
    } })`;
  window.clicks = [];
  const connect = AudioNode.prototype.connect;
  AudioNode.prototype.connect = function (dest, ...rest) {
    if (dest instanceof AudioDestinationNode) {
      const ctx = this.context;
      ctx.audioWorklet.addModule(URL.createObjectURL(new Blob([worklet], { type: 'text/javascript' }))).then(() => {
        const node = new AudioWorkletNode(ctx, 'onsets');
        node.port.onmessage = e => {
          const origins = [];
          const sample = () => {
            const t = ctx.getOutputTimestamp();
            origins.push(t.performanceTime - t.contextTime * 1000);
            if (origins.length < 21) return setTimeout(sample, 10);
            origins.sort((a, b) => a - b);
            window.clicks.push(performance.timeOrigin + origins[10] + e.data * 1000);
          };
          sample();
        };
        connect.call(this, node);
      });
    }
    return connect.call(this, dest, ...rest);
  };
}

async function measure(pages, server, seconds, label, limitMs) {
  // audioshare-dev's clock is CLOCK_MONOTONIC, the same as hrtime; browsers report wall time.
  const wallMinusMono = Date.now() - Number(process.hrtime.bigint()) / 1e6;
  for (const p of pages) await p.evaluate(() => { window.clicks.length = 0; });
  await sleep(seconds * 1000);
  const period = 1000 * (1 + DRIFT / 1e6);
  const offsets = [];
  for (const [i, p] of pages.entries()) {
    const errors = (await p.evaluate(() => window.clicks)).map(t => {
      const since = t - wallMinusMono - server.origin - DELAY;
      return since - Math.round(since / period) * period;
    });
    const worst = Math.max(...errors.map(Math.abs));
    const jumps = await p.evaluate(() => { const j = player.jumps; player.jumps = 0; return j; });
    console.log(`${label}: device ${i + 1}: ${errors.length} clicks, median ${median(errors).toFixed(2)} ms, worst ${worst.toFixed(2)} ms, ${jumps} jumps`);
    assert(errors.length >= seconds - 2, 'clicks are missing');
    offsets.push(errors);
  }
  const medians = offsets.map(median);
  const spread = Math.max(...medians) - Math.min(...medians);
  console.log(`${label}: spread between devices ${spread.toFixed(2)} ms`);
  assert(spread < limitMs, `devices are ${spread} ms apart`);
  assert(Math.max(...offsets.flat().map(Math.abs)) < limitMs * 2, 'a click was far off');
}

(async () => {
  let server = await startServer();
  const proxy = jitterProxy();
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  try {
    const open = async (port, code) => {
      const page = await (await browser.newContext()).newPage();
      page.on('pageerror', e => { console.error(e); process.exitCode = 1; });
      await page.addInitScript(recorder);
      await page.goto(`http://localhost:${port}/#${code}`);
      await page.click('text=Listen on this device');
      return page;
    };

    const stranger = await open(PORT, 'WRONG2');
    await stranger.waitForSelector('text=That code is not right');
    assert.strictEqual(await stranger.evaluate(() => player.source.end), 0, 'audio reached an unpaired device');
    await stranger.close();
    console.log('unpaired device: refused, no audio');

    const pages = [await open(PORT, 'TEST22'), await open(PORT, 'test22'), await open(JITTER_PORT, 'TEST22')];
    for (const p of pages) await p.waitForSelector('text=Playing in sync');
    await sleep(5000);
    await measure(pages, server, 20, 'steady', 5);

    // The Mac app being restarted must not need anyone to touch their device.
    server.child.removeAllListeners('exit');
    server.child.kill('SIGTERM');
    await sleep(1500);
    server = await startServer();
    await sleep(8000);
    await measure(pages, server, 8, 'after restart', 5);
    console.log('PASS');
  } finally {
    server.child.removeAllListeners('exit');
    server.child.kill('SIGTERM');
    await browser.close();
    proxy.close();
  }
  process.exit();
})().catch(e => { console.error(e); process.exit(1); });
