// Renders site/press: the app icon on the macOS icon grid and the directory screenshots composed by
// the screen-*.html pages next to this file (see README.md). Writes into site/press, or the
// directory given as the first argument.
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { pathToFileURL } = require('url');
const { chromium } = require('playwright');

const here = __dirname;
const root = path.resolve(here, '../../..');
const out = path.resolve(process.argv[2] || path.join(root, 'site/press'));
const ictool = '/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool';
const iconDoc = path.join(root, 'UI/LogoStudy/Delivery/GraphSketcher.icon');

function renderIconComposer(size, file) {
  execFileSync(ictool, [iconDoc, '--export-image', '--output-file', file, '--platform', 'macOS',
    '--rendition', 'Default', '--width', String(size), '--height', String(size), '--scale', '1'], { stdio: 'ignore' });
}

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'graphink-press-'));
  const browser = await chromium.launch();
  try {
    // Icons. Icon Composer renders the full-bleed squircle; the macOS grid puts an 824-pixel body
    // on a 1024 canvas with a soft shadow, which is what directories expect from a Mac app.
    renderIconComposer(1024, path.join(out, 'icon-flat-1024.png'));
    const body = path.join(tmp, 'icon-body.png');
    renderIconComposer(824, body);
    const iconPage = await browser.newPage({ viewport: { width: 1024, height: 1024 } });
    await iconPage.setContent(`<html><body style="margin:0;background:transparent">
      <img src="data:image/png;base64,${fs.readFileSync(body).toString('base64')}"
           style="position:absolute;left:100px;top:92px;width:824px;height:824px;
                  filter:drop-shadow(0 10px 10px rgb(0 0 0 / 0.22))"></body></html>`);
    const icon1024 = path.join(out, 'icon-1024.png');
    await iconPage.screenshot({ path: icon1024, omitBackground: true });
    for (const size of [512, 256]) {
      execFileSync('sips', ['-z', String(size), String(size), icon1024, '--out', path.join(out, `icon-${size}.png`)], { stdio: 'ignore' });
    }

    // Screenshots: 2880×1800 PNG, plus a 1440×900 JPEG for forms with upload limits.
    const page = await browser.newPage({ viewport: { width: 2880, height: 1800 }, deviceScaleFactor: 1 });
    const screens = fs.readdirSync(here).filter((f) => /^screenshot-\d+-[\w-]+\.html$/.test(f)).sort();
    for (const f of screens) {
      const name = f.replace(/\.html$/, '');
      await page.goto(pathToFileURL(path.join(here, f)).href, { waitUntil: 'networkidle' });
      await page.evaluate(() => document.fonts.ready);
      const png = path.join(out, `${name}.png`);
      await page.screenshot({ path: png });
      execFileSync('sips', ['-Z', '1440', '-s', 'format', 'jpeg', '-s', 'formatOptions', '88', png,
        '--out', path.join(out, `${name}.jpg`)], { stdio: 'ignore' });
      console.log(`${name}.png, ${name}.jpg`);
    }
  } finally {
    await browser.close();
    fs.rmSync(tmp, { recursive: true, force: true });
  }
})().catch((e) => { console.error(e); process.exit(1); });
