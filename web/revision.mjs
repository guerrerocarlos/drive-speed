import { createHash } from "node:crypto";
import { readFile, readdir, writeFile } from "node:fs/promises";

const directory = new URL("app/drive-speed/", import.meta.url);
const worker = new URL("app/drive-speed-sw.js", import.meta.url);
const source = await readFile(worker, "utf8");
const hash = createHash("sha256");
for (const name of (await readdir(directory)).sort()) {
  if (!name.startsWith(".")) hash.update(name).update(await readFile(new URL(name, directory)));
}
const updated = source.replace(/const revision = "[^"]+";/, 'const revision = "' + hash.digest("hex") + '";');
if (updated !== source) {
  if (process.argv.includes("--check")) throw new Error("Run node revision.mjs to refresh the offline cache revision");
  await writeFile(worker, updated);
}
