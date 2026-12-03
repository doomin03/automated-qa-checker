import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, mkdir, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileHash, prepareAndroidTools } from '../scripts/lib/android-tool-bundle.mjs';

test('portable Android tooling verifies the archive and publishes one writable installation', {
  skip: process.platform !== 'win32',
}, async t => {
  const base = await mkdtemp(join(tmpdir(), 'QA 도구 '));
  t.after(() => rm(base, { recursive: true, force: true }));
  const src = join(base, 'source');
  for (const [name, version] of [['appium','4.0.2'], ['appium-uiautomator2-driver','10.4.2']]) {
    const pkg = join(src, 'node_modules', name);
    await mkdir(pkg, { recursive: true });
    await writeFile(join(pkg, 'package.json'), JSON.stringify({ name, version }));
  }
  await writeFile(join(src, 'node_modules/appium/index.js'), '// fixture');
  const archive = join(base, 'android-tools.tgz');
  execFileSync('tar.exe', ['-czf', archive, '-C', src, 'node_modules'], { windowsHide: true });
  const receipt = join(base, 'android-tools.sha256');
  const sha = await fileHash(archive);
  const profile = join(base, 'profile');
  await writeFile(receipt, '0'.repeat(64));
  await assert.rejects(prepareAndroidTools(base, profile), /손상/);
  await writeFile(receipt, sha);
  const paths = await Promise.all(Array.from({ length: 3 }, () => prepareAndroidTools(base, profile)));
  assert.equal(new Set(paths).size, 1);
  assert.equal(await readFile(join(paths[0], 'installed.sha256'), 'utf8'), sha);
  assert.deepEqual(await readdir(join(profile, 'AutomatedQA/android-tools')), [sha]);
  assert.equal(await prepareAndroidTools(base, profile), paths[0]);
});
