// A fresh worker owns one test. Stop is cooperative so cleanup can finish.
let stopped = false;
self.onmessage = async ({ data }) => {
  if (data.stop) {
    stopped = true;
    return;
  }
  try {
    const elapsed = await benchmark(data.folder, data.size);
    postMessage({ type: stopped ? "stopped" : "done", elapsed });
  } catch (error) {
    const messages = {
      NotAllowedError: "Allow editing in a writable folder or switch to browser storage.",
      NotFoundError: "The test location is unavailable. Check the drive and try again.",
      QuotaExceededError: "Not enough storage. Choose a smaller test or another location.",
      NoModificationAllowedError: "This folder is read-only or busy. Choose another folder.",
      SecurityError: "Storage access is blocked. Check your browser permissions.",
    };
    postMessage({
      type: stopped && error.name === "AbortError" ? "stopped" : "error",
      message: messages[error.name] || error.message || "The storage test failed.",
    });
  }
};

function checkStop() {
  if (stopped) throw new DOMException("Test stopped", "AbortError");
}

async function benchmark(folder, size) {
  if (!folder && navigator.storage.estimate) {
    const { quota, usage } = await navigator.storage.estimate();
    if (quota - usage < size) throw new DOMException("", "QuotaExceededError");
  }
  const directory = folder || await navigator.storage.getDirectory();
  const filename = "drive-speed-" + crypto.randomUUID() + ".tmp";
  // Never intentionally open an existing file for writing.
  try {
    await directory.getFileHandle(filename);
    throw new Error("Filename already exists. Start a new test.");
  } catch (error) {
    if (error.name !== "NotFoundError") throw error;
  }
  const block = new Uint8Array(4 * 1024 * 1024);
  function randomize() {
    for (let i = 0; i < block.length; i += 65536) {
      crypto.getRandomValues(block.subarray(i, i + 65536));
    }
  }
  randomize();
  checkStop();
  const file = await directory.getFileHandle(filename, { create: true });
  try {
    const sync = !folder && file.createSyncAccessHandle;
    if (!sync && !file.createWritable) throw new Error("This browser cannot write files. Try desktop Chrome or Edge.");
    const start = performance.now();
    await transfer(file, size, block, sync, "prepare");
    await transfer(file, size, block, sync, "read");
    checkStop();
    // A writable stream stages a replacement alongside the original. Free the
    // prepared data before timing the write so large tests need only one file.
    if (!sync) await (await file.createWritable()).close();
    randomize();
    await transfer(file, size, block, sync, "write");
    return (performance.now() - start) / 1000;
  } finally {
    try {
      await directory.removeEntry(filename);
    } catch (error) {
      if (error.name !== "NotFoundError") throw new Error("Could not remove " + filename + ". Delete it from the test folder.");
    }
  }
}

async function transfer(file, size, block, sync, phase) {
  checkStop();
  const writing = phase !== "read";
  const access = sync ? await file.createSyncAccessHandle() : null;
  const stream = !sync && writing ? await file.createWritable() : null;
  const snapshot = !sync && !writing ? await file.getFile() : null;
  const words = new Uint32Array(block.buffer);
  let bytes = 0;
  let closed = false;
  const start = performance.now();
  let last = start;

  function report(final) {
    last = performance.now();
    const ms = Math.max(0.01, last - start);
    if (phase === "prepare") {
      postMessage({ type: "preparing", bytes, size });
    } else {
      postMessage({ type: "sample", phase, bytes, size, speed: bytes / ms / 1000, final });
    }
  }

  try {
    while (bytes < size) {
      checkStop();
      const chunk = block.subarray(0, Math.min(block.length, size - bytes));
      if (writing) {
        // Give each 4 KiB page a unique tag without timing random generation.
        for (let i = 0; i < chunk.length / 4; i += 1024) words[i] = bytes / 4 + i;
      }
      let count;
      if (access) {
        count = writing ? access.write(chunk, { at: bytes }) : access.read(chunk, { at: bytes });
      } else if (writing) {
        await stream.write(chunk);
        count = chunk.length;
      } else {
        const data = await snapshot.slice(bytes, bytes + chunk.length).arrayBuffer();
        count = data.byteLength;
      }
      if (!count) throw new Error("The file transfer ended early. Check the drive and free space.");
      bytes += count;
      if (performance.now() - last >= 60 && bytes < size) {
        report(false);
        // Synchronous OPFS calls must yield to process the Stop button.
        if (access) await new Promise(resolve => setTimeout(resolve, 0));
      }
    }
    if (access) {
      if (writing) access.flush();
      access.close();
    }
    if (stream) await stream.close();
    closed = true;
    checkStop();
    report(true);
  } finally {
    if (!closed) {
      if (access) access.close();
      if (stream) await stream.abort().catch(() => {});
    }
  }
}
