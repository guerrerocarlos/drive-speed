const $ = id => document.getElementById(id);
const choose = $("choose");
const clear = $("clear");
const size = $("size");
const run = $("run");
const status = $("status");
const canPick = !!window.showDirectoryPicker;
const hasStorage = !!navigator.storage?.getDirectory;
let folder = null;
let worker = null;
const gaugeMaximum = 4_000;

function gauge(id, title, color, arrow) {
  const root = $(id);
  const ticks = Array.from({ length: 53 }, (_, i) => {
    const major = i % 4 === 0;
    return `<path transform="rotate(${140 + 5*i})" d="M106 0H${major ? 96 : 102}"
      stroke="white" opacity="${major ? .56 : .26}" stroke-width="${major ? 1.8 : 1.2}"/>`;
  });
  const d = "M-91.925 77.135A120 120 0 1 1 91.925 77.135";
  root.innerHTML = `<svg viewBox="-138 -134 276 251" role="img" aria-label="${title}">
    <defs>
      <linearGradient id="${id}-gradient">
        <stop stop-color="${color}"/><stop offset=".84" stop-color="currentColor"/>
      </linearGradient>
      <radialGradient id="${id}-glow">
        <stop stop-color="currentColor" stop-opacity=".08"/><stop offset="1" stop-color="currentColor" stop-opacity="0"/>
      </radialGradient>
    </defs>
    <circle r="126" fill="url(#${id}-glow)"/>
    <path class="arc" d="${d}"/>
    <path class="arc active" d="${d}" pathLength="100" stroke-dasharray="0 101"/>
    ${ticks.join("")}
    <path d="${arrow}" fill="none" stroke="currentColor" stroke-width="2.4" transform="translate(-39 -54)"/>
    <text class="caption" x="12" y="-38">${title}</text>
    <text class="number" y="20">0</text>
    <text class="units" y="48">MB/s</text>
    <text x="-92" y="105">0</text><text class="limit" x="92" y="105">${gaugeMaximum.toLocaleString("en-US")}</text>
  </svg>`;
  const arc = root.querySelector(".active");
  arc.style.stroke = "url(#" + id + "-gradient)";
  const value = root.querySelector(".number");
  return speed => {
    const text = speed ? speed.toFixed(speed < 10 ? 2 : 1) : "0";
    value.textContent = text;
    value.style.fontSize = text.length > 6 ? "42px" : "52px";
    root.querySelector("svg").setAttribute("aria-label", title + " " + text + " MB/s");
    arc.setAttribute("stroke-dasharray", Math.min(100, 100 * speed / gaugeMaximum) + " 101");
  };
}

const gauges = {
  write: gauge("write", "Write", "#ff6042", "M9 0v14M3 8l6 6 6-6M1 18h16"),
  read: gauge("read", "Read", "#299afa", "M9 18V4M3 10l6-6 6 6M1 0h16"),
};

function reset() {
  gauges.write(0);
  gauges.read(0);
  status.className = "";
  const label = size.selectedOptions[0].textContent;
  status.textContent = `Reads ${label}, then writes ${label}`;
}

function controls() {
  size.disabled = choose.disabled = clear.disabled = !!worker;
  run.disabled = !hasStorage && !folder;
  run.classList.toggle("running", !!worker);
  run.querySelector("path").setAttribute("d", worker ? "M5 5H19V19H5Z" : "M6 4 19 12 6 20Z");
  run.querySelector("span").textContent = worker ? "Stop test" : "Start test";
}

function selectFolder(handle) {
  folder = handle;
  $("name").textContent = folder?.name || "Browser storage";
  $("name").title = $("name").textContent;
  $("test-note").hidden = !folder && !hasStorage;
  $("test-source").textContent = folder
    ? "Your browser reads and writes a temporary file in the selected folder."
    : "Your browser reads and writes a temporary file in this site’s private storage on your device.";
  clear.hidden = !folder || !hasStorage;
  choose.textContent = folder ? "Change folder" : "Choose folder";
  reset();
  controls();
}

choose.onclick = async () => {
  try {
    selectFolder(await window.showDirectoryPicker({ mode: "readwrite" }));
  } catch (e) {
    if (e.name === "AbortError") return;
    status.className = "error";
    status.textContent = "Choose a writable folder and allow access to test it.";
  }
};
clear.onclick = () => selectFolder(null);
size.onchange = reset;
$("info").onclick = () => document.querySelector("dialog").showModal();

function finish(message, state) {
  worker?.terminate();
  worker = null;
  controls();
  if (state !== "done") reset();
  status.className = state;
  status.textContent = message;
}

function handleMessage({ data }) {
  if (data.type === "preparing" || data.type === "sample") {
    if (data.type === "sample") gauges[data.phase](data.speed);
    if (!run.disabled) {
      const verb = data.type === "preparing" ? "Preparing read test" : data.phase === "read" ? "Reading" : "Writing";
      status.textContent = verb + " · " + Math.floor(data.bytes / 1e6) + " of " + data.size / 1e6 + " MB";
    }
  } else if (data.type === "done") {
    finish("Test complete in " + data.elapsed.toFixed(2) + " s", "done");
  } else if (data.type === "stopped") {
    finish("Test stopped", "");
  } else {
    finish(data.message, "error");
  }
}

run.onclick = () => {
  if (worker) {
    run.disabled = true;
    status.textContent = "Stopping and removing the test file…";
    worker.postMessage({ stop: true });
    return;
  }
  reset();
  status.textContent = "Preparing read test…";
  try {
    worker = new Worker("worker.js");
    worker.onmessage = handleMessage;
    worker.onerror = () => finish("Test interrupted. Check the folder for a drive-speed temporary file.", "error");
    controls();
    worker.postMessage({ folder, size: Number(size.value) * 1e6 });
  } catch {
    finish("Could not start the test. Try a different browser or location.", "error");
  }
};

window.addEventListener("beforeunload", event => {
  if (worker) {
    event.preventDefault();
    event.returnValue = true;
  }
});
choose.hidden = !canPick;
if (!canPick || !hasStorage) {
  $("support").hidden = false;
  $("support").textContent = !canPick && !hasStorage
    ? "Storage testing is unavailable here. Open this page in desktop Chrome or Edge."
    : !canPick ? "To test a specific drive, open this page in desktop Chrome or Edge."
    : "Browser storage unavailable. Choose a folder to start.";
}
selectFolder(null);
