// Listens to the app from a few emulated devices until killed.
const { chromium, devices } = require('playwright');
(async () => {
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  for (const name of ['iPhone 14', 'iPad Pro 11', 'Pixel 7']) {
    const page = await (await browser.newContext(devices[name])).newPage();
    await page.goto(`http://127.0.0.1:8730/#${process.argv[2]}`);
    await page.click('text=Listen on this device');
  }
  setTimeout(() => {}, 120000);
})();
