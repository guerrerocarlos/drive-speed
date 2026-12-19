import assert from "node:assert/strict";
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { chromium } from "playwright";

const route = "/app/drive-speed";
const server = createServer(async (request, response) => {
  const path = request.url.replace(/^\/app\/drive-speed\/?$/, route + "/index.html");
  const mime = { webmanifest: "application/manifest+json", png: "image/png", css: "text/css", js: "text/javascript", html: "text/html", svg: "image/svg+xml" };
  try {
    if (path !== "/app/drive-speed-sw.js" && !/^\/app\/drive-speed\/[\w-]+\.\w+$/.test(path)) throw new Error();
    const content = await readFile(new URL("." + path, import.meta.url));
    response.writeHead(200, { "Content-Type": mime[path.split(".").pop()] });
    response.end(content);
  } catch {
    response.writeHead(404).end();
  }
});

async function test(page, url) {
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  const origin = new URL(url).origin;
  const production = origin === "https://carlosguerrero.com" || origin === "https://www.carlosguerrero.com";
  const beacons = [];
  let blocked = 0;
  page.context().on("request", request => {
    // Playwright emits request events even for CSP rejections.
    if (production && request.method() === "GET" && request.resourceType() === "script" &&
        request.url().startsWith("https://static.cloudflareinsights.com/beacon.min.js/")) {
      beacons.push(request);
      return;
    }
    if (new URL(request.url()).origin !== origin || request.method() !== "GET") {
      errors.push("Unexpected network activity: " + request.url());
    }
  });
  page.on("console", m => {
    if (m.type() !== "error") return;
    // Cloudflare can inject Web Analytics into production HTML. The benchmark
    // must block it. The request check above also catches any actual traffic.
    if (production && m.text().startsWith("Loading the script 'https://static.cloudflareinsights.com/beacon.min.js/")
        && m.text().includes("Content Security Policy") && m.text().includes("has been blocked")) {
      blocked++;
      return;
    }
    errors.push(m.text());
  });
  page.setDefaultTimeout(12000);
  await page.addInitScript(() => {
    window.samples = [];
    window.Worker = class extends Worker {
      constructor(...args) {
        super(...args);
        this.addEventListener("message", ({ data }) => {
          if (data.type === "preparing" || data.type === "sample") window.samples.push(data);
        });
      }
    };
  });
  await page.goto(url);
  const version = (await readFile(new URL("../VERSION", import.meta.url), "utf8")).trim();
  assert.equal(await page.locator("#version").innerText(), "v" + version);
  assert.deepEqual(await page.locator(".gauge .caption").allTextContents(), ["Write", "Read"]);
  async function checkOrder(size) {
    const samples = await page.evaluate(() => window.samples.splice(0));
    assert.ok(samples.every(s => s.type === "sample" && s.size === size));
    assert.deepEqual(samples.filter(s => s.final).map(s => [s.phase, s.bytes]), [["write", size], ["read", size]]);
    const readStart = samples.findIndex(s => s.phase === "read");
    assert.equal(readStart, samples.findIndex(s => s.phase === "write" && s.final) + 1);
    assert.ok(samples.slice(readStart).every(s => s.phase === "read"));
  }
  const status = page.locator("#status");
  const start = page.locator("#run");
  const note = page.locator("#test-note");
  async function checkNote(location) {
    assert.ok(await note.isVisible());
    assert.match(await note.innerText(), location);
    assert.match(await note.innerText(), /cached in RAM/);
    assert.equal(await start.getAttribute("aria-describedby"), "test-note");
  }
  const capture = async name => {
    if (process.env.SHOTS) await page.screenshot({ path: process.env.SHOTS + "/" + name + ".png" });
  };
  const limits = page.locator(".gauge .limit");
  assert.deepEqual(await limits.allTextContents(), ["4,000", "4,000"]);
  await checkNote(/private storage/);
  assert.equal(await status.innerText(), "Writes 256 MB, then reads 256 MB");
  await capture("idle");
  await page.selectOption("#size", "64");
  await start.click();
  await status.filter({ hasText: /complete|failed|could not/i }).waitFor();
  assert.match(await status.innerText(), /Test complete/);
  const rates = await page.locator(".number").allTextContents();
  assert.ok(rates.length === 2 && rates.every(n => Number(n) > 0));
  await checkOrder(64e6);
  await checkNote(/private storage/);
  console.log("Browser storage MB/s", rates);
  await capture("results");
  assert.deepEqual(await page.evaluate(async () => {
    const root = await navigator.storage.getDirectory();
    return Array.fromAsync(root.keys());
  }), []);

  // The chooser is simulated with a real directory in the fresh browser profile.
  // This exercises the same async stream code used with a user-selected folder.
  await page.evaluate(() => {
    window.showDirectoryPicker = async () => {
      const root = await navigator.storage.getDirectory();
      const folder = await root.getDirectoryHandle("Test drive", { create: true });
      await folder.getFileHandle("keep.txt", { create: true });
      return folder;
    };
  });
  await page.click("#choose");
  await page.getByText("Test drive", {exact:true}).waitFor();
  await checkNote(/selected folder/);
  await page.selectOption("#size", "256");
  await start.click();
  await status.filter({ hasText: "Test complete" }).waitFor();
  await checkOrder(256e6);
  console.log("Folder stream MB/s", await page.locator(".number").allTextContents());
  await page.selectOption("#size", "1000");
  assert.equal(await status.innerText(), "Writes 1 GB, then reads 1 GB");
  // Keep the cancellation fixture within the same storage budget as the full
  // folder test. Click immediately on write progress, even on fast disks.
  await page.selectOption("#size", "256");
  await page.evaluate(() => {
    const status = document.getElementById("status");
    const observer = new MutationObserver(() => {
      if (!status.textContent.startsWith("Writing ·")) return;
      observer.disconnect();
      document.getElementById("run").click();
    });
    observer.observe(status, { childList: true });
  });
  await start.click();
  await status.filter({ hasText: /Test stopped|Test complete/ }).or(page.locator("#status.error")).waitFor();
  assert.equal(await status.innerText(), "Test stopped");
  await checkNote(/selected folder/);
  assert.deepEqual(await page.evaluate(async () => {
    const root = await navigator.storage.getDirectory();
    return Array.fromAsync((await root.getDirectoryHandle("Test drive")).keys());
  }), ["keep.txt"]);
  await page.click("#clear");
  await page.getByText("Browser storage", {exact:true}).waitFor();
  await checkNote(/private storage/);
  for (const width of [320, 390, 620, 768]) {
    await page.setViewportSize({ width, height: 720 });
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    if (width === 390) await capture("mobile");
  }
  // Deterministic readings on either side of the dial limit, independent of the host drive.
  await page.evaluate(() => {
    window.Worker = class {
      postMessage() {
        for (const [phase, speed] of [["write", 2000], ["read", 6400]]) {
          this.onmessage({ data: { type: "sample", phase, speed, bytes: 64e6, size: 64e6 } });
        }
        this.onmessage({ data: { type: "done", elapsed: 1 } });
      }
      terminate() {}
    };
  });
  await start.click();
  assert.deepEqual(await limits.allTextContents(), ["4,000", "4,000"]);
  assert.deepEqual(await page.locator(".number").allTextContents(), ["2000.0", "6400.0"]);
  assert.deepEqual(await page.locator(".arc.active").evaluateAll(arcs =>
    arcs.map(arc => parseFloat(arc.getAttribute("stroke-dasharray")))), [50, 100]);

  await page.addInitScript(() => { window.showDirectoryPicker = undefined; });
  await page.reload();
  assert.ok(await page.locator("#choose").isHidden());
  assert.ok(await page.locator("#support").isVisible());
  await checkNote(/private storage/);
  assert.deepEqual(errors, []);
  assert.equal(beacons.length, blocked);
  for (const request of beacons) {
    assert.ok(request.failure(), "Expected Cloudflare Web Analytics to be blocked by CSP");
    assert.equal(await request.response(), null);
  }
  if (blocked) console.log("Confirmed CSP blocked Cloudflare Web Analytics");
  console.log("Passed storage, stream, cancellation, cleanup, responsive and fallback checks");
}

async function testInstall(browser, url) {
  for (const platform of ["macOS", "Windows", "Linux", "iPad"]) {
    const page = await browser.newPage({ viewport: { width: 1000, height: 800 } });
    page.setDefaultTimeout(12000);
    await page.addInitScript(os => {
      Object.defineProperty(navigator, "userAgentData", { value: { platform: os === "iPad" ? "macOS" : os } });
      Object.defineProperty(navigator, "maxTouchPoints", { value: os === "iPad" ? 5 : 0 });
      Object.defineProperty(navigator, "clipboard", { value: { writeText: async value => { window.copied = value; } } });
      // Exercise the manual install instructions independently of Chrome's install prompt.
      window.addEventListener("beforeinstallprompt", e => {
        if (e.isTrusted) { e.preventDefault(); e.stopImmediatePropagation(); }
      });
    }, platform);
    await page.goto(url);
    const install = page.locator("#install");
    if (platform === "macOS") {
      assert.equal(await install.innerText(), "Download for Apple Silicon");
      await install.click();
      assert.ok(await page.locator("#brew").isVisible());
      assert.doesNotMatch(await page.locator("#brew").innerText(), /\bquit\b/i);
      assert.match(await page.locator("#brew-title").innerText(), /^Download /);
      const guide = await page.locator("#brew").textContent();
      assert.match(guide, /first launch, Drive Speed adds a shortcut to Applications/);
      assert.doesNotMatch(guide, /drive-speed-app|cask|twice for trust/);
      assert.match(guide, /Add to Applications/);
      assert.match(guide, /brew upgrade guerrerocarlos\/tap\/drive-speed/);
      assert.doesNotMatch(guide, /--fetch-HEAD|Swift 6|xcode-select/);
      assert.doesNotMatch(await page.locator("#brew").innerText(), /\.dmg/i);
      await page.click("#copy");
      assert.equal(await page.evaluate(() => window.copied), "brew install guerrerocarlos/tap/drive-speed && drive-speed");
      if (process.env.SHOTS) await page.screenshot({ path: process.env.SHOTS + "/brew.png" });
      await page.keyboard.press("Escape");
      assert.ok(await page.locator("#brew").isHidden());
    } else if (platform === "iPad") {
      assert.ok(await install.isHidden());
    } else {
      const linux = platform === "Linux";
      assert.equal(await install.innerText(), linux ? "Download .deb" : "Download app");
      if (linux) {
        const menu = page.locator("#linux-install");
        assert.ok(await menu.isHidden());
        await install.click();
        assert.ok(await menu.isVisible());
        assert.equal(await install.getAttribute("aria-expanded"), "true");
        const trigger = await install.boundingBox();
        const panel = await menu.boundingBox();
        assert.ok(panel.y >= trigger.y + trigger.height && panel.y - trigger.y - trigger.height < 12);
        const links = await menu.locator("a").evaluateAll(nodes => nodes.map(a => a.href));
        for (const arch of ["amd64", "arm64"]) {
          for (const format of ["deb", "tar.gz"]) {
            assert.ok(links.includes(`https://github.com/guerrerocarlos/drive-speed/releases/latest/download/DriveSpeed-linux-${arch}.${format}`));
          }
        }
        if (process.env.SHOTS) await page.screenshot({ path: process.env.SHOTS + "/linux.png" });
        await page.keyboard.press("Tab");
        assert.ok(await menu.locator("a").first().evaluate(el => el === document.activeElement));
        await page.keyboard.press("Escape");
        assert.ok(await menu.isHidden());
        assert.ok(await install.evaluate(el => el === document.activeElement));
        await install.click();
        await page.locator("h1").click();
        assert.equal(await install.getAttribute("aria-expanded"), "false");
        await page.setViewportSize({ width: 360, height: 740 });
        await install.click();
        const narrow = await menu.boundingBox();
        assert.ok(narrow.x >= 0 && narrow.x + narrow.width <= 360);
        await install.click();
        assert.ok(await menu.isHidden());
        await install.click();
      }
      const webInstall = linux ? page.locator("#install-web") : install;
      if (linux) assert.equal(await webInstall.innerText(), "Download the web app instead");
      await webInstall.click();
      assert.ok(await page.locator("#web-install").isVisible());
      assert.match(await page.locator("#web-title").innerText(), /^Download /);
      await page.locator("#offline").filter({ hasText: "ready to use offline" }).waitFor();
      await page.keyboard.press("Escape");
      await page.evaluate(() => {
        const event = new Event("beforeinstallprompt");
        event.prompt = async () => { window.prompted = true; };
        window.dispatchEvent(event);
      });
      if (linux) await install.click();
      await webInstall.click();
      assert.ok(await page.evaluate(() => window.prompted));
      await page.evaluate(() => window.dispatchEvent(new Event("appinstalled")));
      assert.ok(await webInstall.isHidden());
      if (linux) assert.ok(await install.isVisible());
      await page.waitForFunction(() => navigator.serviceWorker.controller !== null);
      await page.context().setOffline(true);
      await page.reload();
      await page.selectOption("#size", "64");
      await page.click("#run");
      await page.locator("#status.done").waitFor();
    }
    await page.close();
    console.log("Passed install checks for", platform);
  }
}

await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
let browser;
try {
  browser = await chromium.launch({ channel: "chrome" });
  const page = await browser.newPage({ viewport: { width: 1060, height: 800 } });
  const url = process.env.TEST_URL || "http://127.0.0.1:" + server.address().port + route;
  await test(page, url);
  await testInstall(browser, url);
} finally {
  await browser?.close();
  server.close();
}
