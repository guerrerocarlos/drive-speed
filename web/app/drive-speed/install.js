const byId = id => document.getElementById(id);
const button = byId("install");
const display = matchMedia("(display-mode: standalone)");

function setupMac() {
  const dialog = byId("brew");
  const copy = byId("copy");
  button.querySelector("span").textContent = "Install for Apple Silicon";
  button.onclick = () => dialog.showModal();
  dialog.onclose = () => { copy.textContent = "Copy commands"; };
  copy.onclick = async () => {
    const commands = byId("commands");
    try {
      await navigator.clipboard.writeText(commands.textContent);
      copy.textContent = "Copied";
    } catch {
      const range = document.createRange();
      range.selectNodeContents(commands);
      const selection = getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      copy.textContent = "Press ⌘C to copy";
    }
  };
}

async function prepareOffline() {
  const status = byId("offline");
  try {
    const registration = await navigator.serviceWorker.register("/app/drive-speed-sw.js", {
      scope: "/app/drive-speed",
      updateViaCache: "none",
    });
    const update = () => {
      if (registration.waiting) status.textContent = "Update ready. Close all Drive Speed tabs and windows to apply it.";
      else if (registration.active) status.textContent = "Drive Speed is ready to use offline.";
      else if (!registration.installing) status.textContent = "Offline setup failed. Reconnect and reload to retry.";
    };
    function watch() {
      registration.installing?.addEventListener("statechange", update);
      update();
    }
    watch();
    registration.addEventListener("updatefound", watch);
  } catch {
    status.textContent = "Offline setup is unavailable. Reconnect and reload to retry.";
  }
}

function setupWeb(trigger) {
  const dialog = byId("web-install");
  let prompt;
  window.addEventListener("beforeinstallprompt", event => {
    event.preventDefault();
    prompt = event;
  });
  window.addEventListener("appinstalled", () => {
    prompt = null;
    trigger.hidden = true;
    dialog.close();
  });
  trigger.onclick = async () => {
    trigger.closest("dialog")?.close();
    if (!prompt) return dialog.showModal();
    const event = prompt;
    prompt = null;
    try { await event.prompt(); }
    catch { dialog.showModal(); }
  };
  const manifest = document.createElement("link");
  manifest.rel = "manifest";
  manifest.href = "manifest.webmanifest";
  document.head.append(manifest);
  prepareOffline();
}

const platform = navigator.userAgentData?.platform || navigator.platform;
const mobile = navigator.userAgentData?.mobile || /Android|iPhone|iPad|iPod|CrOS/i.test(navigator.userAgent);
const mac = /^Mac/i.test(platform) && navigator.maxTouchPoints <= 1;
const linux = /^Linux/i.test(platform);
const desktopWeb = /^(Windows|Win32)/i.test(platform) && "serviceWorker" in navigator;
if (!mobile && (mac || linux || desktopWeb)) {
  button.hidden = display.matches;
  display.addEventListener("change", () => { button.hidden = display.matches; });
  if (mac) setupMac();
  else if (linux) {
    button.querySelector("span").textContent = "Install for Linux";
    button.onclick = () => byId("linux-install").showModal();
    if ("serviceWorker" in navigator) {
      byId("install-web").hidden = false;
      setupWeb(byId("install-web"));
    }
  } else setupWeb(button);
}
