import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { cp, mkdir, mkdtemp, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const source = resolve(root, 'apps/app/build/windows/x64/runner/Release');
const releases = resolve(root, 'artifacts/releases');
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const readJson = async path => JSON.parse(await readFile(path, 'utf8'));
const pin = await readJson(resolve(root, 'apps/app/engine-runtime-pin.json'));
assert.match(pin.engineVersion, /^[0-9A-Za-z][0-9A-Za-z.+-]*$/);

async function inventory(directory) {
  const files = {};
  async function walk(dir) {
    const entries = await readdir(dir, { withFileTypes: true });
    entries.sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
    for (const entry of entries) {
      const path = resolve(dir, entry.name);
      if (entry.isDirectory()) await walk(path);
      else {
        assert(entry.isFile(), 'Release files must be regular files: ' + path);
        files[relative(directory, path).replaceAll('\\', '/')] = digest(await readFile(path));
      }
    }
  }
  await walk(directory);
  return files;
}

const embedded = await readJson(resolve(source, 'data/flutter_assets/assets/desktop-engine-runtime.json'));
assert.equal(embedded.engineVersion, pin.engineVersion);
assert.equal(embedded.sha256, pin.sha256);
const files = await inventory(source);
assert.equal(files['data/flutter_assets/assets/desktop-engine-contract.json'], pin.bundleSha256);
assert.equal(files['data/flutter_assets/assets/desktop-authoring-contract.json'], pin.authoringBundleSha256);
assert(files['data/app.so'] && files['automated_qa_desktop.exe']);
const manifestSha256 = digest(JSON.stringify(files));
const output = resolve(releases, 'desktop-' + pin.engineVersion + '-' + manifestSha256);
const release = resolve(output, 'Release');
const manifestPath = resolve(output, 'manifest.json');

async function verifyRecordedRelease() {
  const manifest = await readJson(manifestPath);
  assert.equal(manifest.engineVersion, pin.engineVersion);
  assert.equal(manifest.archiveSha256, pin.sha256);
  assert.equal(manifest.manifestSha256, manifestSha256);
  assert.deepEqual(manifest.files, files);
  assert.deepEqual(await inventory(release), files);
}

if (process.argv.length === 3 && process.argv[2] === '--manifest-path') {
  await verifyRecordedRelease();
  console.log(manifestPath);
} else {
  assert.equal(process.argv.length, 2, 'Expected no arguments or --manifest-path');
  await mkdir(releases, { recursive: true });
  const outputs = await readdir(releases);
  if (!outputs.includes(relative(releases, output))) {
    const stage = await mkdtemp(resolve(releases, '.desktop-release-'));
    try {
      const stagedRelease = resolve(stage, 'Release');
      await cp(source, stagedRelease, { recursive: true, errorOnExist: true, force: false });
      assert.deepEqual(await inventory(stagedRelease), files);
      const writeJson = (name, value) => writeFile(resolve(stage, name), JSON.stringify(value, null, 2) + '\n');
      await writeJson('manifest.json', {
        engineVersion: pin.engineVersion, archiveSha256: pin.sha256, sourceDirectory: source,
        releaseDirectory: release, files, manifestSha256, timestamp: new Date().toISOString(),
      });
      const directory = resolve(root, 'apps/app/lib');
      const sources = await inventory(directory);
      await writeJson('source-manifest.json', { directory, files: sources, manifestSha256: digest(JSON.stringify(sources)) });
      try {
        await rename(stage, output);
      } catch (error) {
        if (!['EEXIST', 'ENOTEMPTY', 'EPERM'].includes(error.code)) throw error;
        await verifyRecordedRelease();
      }
    } finally {
      await rm(stage, { recursive: true, force: true });
    }
  }
  await verifyRecordedRelease();
  console.log(JSON.stringify({ release, files: Object.keys(files).length, manifestSha256, appSo: files['data/app.so'] }, null, 2));
}
