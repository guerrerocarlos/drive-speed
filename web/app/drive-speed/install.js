const byId = id => document.getElementById(id);
const button = byId("install");
const display = matchMedia("(display-mode: standalone)");

function setupMac() {
  const dialog = byId("brew");
  const copy = byId("copy");
  button.querySelector("span").textContent = "Download for Apple Silicon";
  button.onclick = () => dialog.showModal();
  dialog.onclose = () => { copy.textContent = "Copy command"; };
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

function setupLinux() {
  const control = byId("install-control");
  const menu = byId("linux-install");
  button.querySelector("span").textContent = "Download .deb";
  button.setAttribute("aria-controls", menu.id);
  function show(open) {
    menu.hidden = !open;
    button.setAttribute("aria-expanded", String(open));
  }
  show(false);
  button.onclick = () => show(menu.hidden);
  const dismiss = event => {
    if (!menu.hidden && !control.contains(event.target)) show(false);
  };
  document.addEventListener("click", dismiss);
  document.addEventListener("focusin", dismiss);
  document.addEventListener("keydown", event => {
    if (!menu.hidden && event.key === "Escape") {
      show(false);
      button.focus();
    }
  });
  menu.addEventListener("click", event => {
    if (event.target.closest("a, button")) {
      show(false);
      button.focus();
    }
  }, true);
  if ("serviceWorker" in navigator) {
    byId("install-web").hidden = false;
    setupWeb(byId("install-web"));
  }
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
  else if (linux) setupLinux();
  else setupWeb(button);
}
