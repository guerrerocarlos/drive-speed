import assert from "node:assert/strict";
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { chromium } from "playwright";

const route = "/app/drive-speed";
const server = createServer(async (request, response) => {
  const path = request.url.replace(/^\/app\/drive-speed\/?$/, route + "/index.html");
  const mime = { css: "text/css", js: "text/javascript", html: "text/html", svg: "image/svg+xml" };
  try {
    if (!/^\/app\/drive-speed\/[\w-]+\.\w+$/.test(path)) throw new Error();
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
  page.on("console", m => { if (m.type() === "error") errors.push(m.text()); });
  page.setDefaultTimeout(12000);
  await page.goto(url);
  const status = page.locator("#status");
  const start = page.locator("#run");
  const capture = async name => {
    if (process.env.SHOTS) await page.screenshot({ path: process.env.SHOTS + "/" + name + ".png" });
  };
  await capture("idle");
  await page.selectOption("#size", "64");
  await start.click();
  await status.filter({ hasText: /complete|failed|could not/i }).waitFor();
  assert.match(await status.innerText(), /Test complete/);
  const rates = await page.locator(".number").allTextContents();
  assert.ok(rates.length === 2 && rates.every(n => Number(n) > 0));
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
  await start.click();
  await status.filter({ hasText: "Test complete" }).waitFor();
  console.log("Folder stream MB/s", await page.locator(".number").allTextContents());
  await page.selectOption("#size", "1000");
  await start.click();
  await status.filter({ hasText: "Writing" }).waitFor();
  await start.click();
  await status.filter({ hasText: "Test stopped" }).waitFor();
  assert.deepEqual(await page.evaluate(async () => {
    const root = await navigator.storage.getDirectory();
    return Array.fromAsync((await root.getDirectoryHandle("Test drive")).keys());
  }), ["keep.txt"]);
  await page.click("#clear");
  await page.getByText("Browser storage", {exact:true}).waitFor();
  for (const width of [320, 390, 620, 768]) {
    await page.setViewportSize({ width, height: 720 });
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    if (width === 390) await capture("mobile");
  }
  await page.addInitScript(() => { window.showDirectoryPicker = undefined; });
  await page.reload();
  assert.ok(await page.locator("#choose").isHidden());
  assert.ok(await page.locator("#support").isVisible());
  assert.deepEqual(errors, []);
  console.log("Passed storage, stream, cancellation, cleanup, responsive and fallback checks");
}

await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
let browser;
try {
  browser = await chromium.launch({ channel: "chrome" });
  const page = await browser.newPage({ viewport: { width: 1060, height: 800 } });
  await test(page, process.env.TEST_URL || "http://127.0.0.1:" + server.address().port + route);
} finally {
  await browser?.close();
  server.close();
}
