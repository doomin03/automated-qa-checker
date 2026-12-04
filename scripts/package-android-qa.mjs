import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { copyFile, link, lstat, mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { basename, dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { fileHash } from './lib/android-tool-bundle.mjs';
import { portableReleaseOutput } from './lib/portable-release-path.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const release = resolve(process.argv[2] ?? join(portableReleaseOutput(root), 'Release'));
const output = resolve(process.argv[3] ?? join(dirname(release), 'Android-QA-Windows-x64.zip'));
const pin = JSON.parse(await readFile(join(root, 'apps/app/engine-runtime-pin.json')));
const manifest = JSON.parse(await readFile(join(dirname(release), 'manifest.json')));
assert.equal(manifest.archiveSha256, pin.sha256);
const embedded = JSON.parse(await readFile(join(release, 'data/flutter_assets/assets/desktop-installation.json')));
assert(embedded.portable && embedded.sha256 === pin.sha256, 'Build the portable desktop first');
assert.equal(await fileHash(join(release, 'portable-runtime.json')), manifest.runtimeManifestSha256);
const npm = join(dirname(process.execPath), 'node_modules/npm/bin/npm-cli.js');
await mkdir(dirname(output), { recursive: true });
const stage = await mkdtemp(join(dirname(output), 'android-package-'));
try {
  const install = join(stage, 'install');
  const overlay = join(stage, 'overlay');
  const tools = join(overlay, 'tools');
  await mkdir(install);
  await mkdir(tools, { recursive: true });
  for (const file of ['package.json', 'package-lock.json']) {
    await copyFile(join(root, 'scripts/android-runtime', file), join(install, file));
  }
  execFileSync(process.execPath, [npm, 'ci', '--ignore-scripts', '--no-audit', '--no-fund', '--prefer-offline'], {
    cwd: install, stdio: 'inherit', windowsHide: true,
  });
  const archive = join(tools, 'android-tools.tgz');
  execFileSync('tar.exe', ['-czf', archive, '--exclude=node_modules/.cache', '--exclude=node_modules/.package-lock.json',
    '-C', install, 'package.json', 'package-lock.json', 'node_modules'], { windowsHide: true });
  await writeFile(join(tools, 'android-tools.sha256'), await fileHash(archive) + '\n');
  for (const file of ['QA-Checker.cmd', 'Android-QA.cmd', 'scripts/start-android-qa.mjs', 'scripts/lib/android-tool-bundle.mjs','scripts/lib/windows-process-job.mjs','scripts/lib/register-process-job.ps1']) {
    await mkdir(dirname(join(overlay, file)), { recursive: true });
    await copyFile(join(root, file), join(overlay, file));
  }
  await copyFile(join(root, 'docs/android-windows-release.md'), join(overlay, 'README.md'));
  const releaseFiles = Object.keys(manifest.files);
  const canonical = await realpath(release);
  for (const file of releaseFiles) {
    assert(!/[\r\n\\:]/.test(file) && !file.startsWith('-') && file.split('/').every(part => part && part !== '.' && part !== '..'));
    const source = join(release, file);
    const rel = relative(canonical, await realpath(source));
    assert(rel && !isAbsolute(rel) && !rel.startsWith('..') && (await lstat(source)).isFile());
    const copy = join(overlay, file);
    await mkdir(dirname(copy), { recursive: true });
    await copyFile(source, copy);
    assert.equal(await fileHash(copy), manifest.files[file], 'Release file changed: ' + file);
  }
  const archiveZip = join(stage, 'ready.zip');
  execFileSync('tar.exe', ['-a', '-cf', archiveZip, '-C', overlay, '.'], { windowsHide: true });
  // Both paths are on the same volume. Publish the complete ZIP without
  // replacing a previous release or exposing a partially written archive.
  await link(archiveZip, output);
  console.log(await fileHash(output) + '  ' + basename(output));
} finally {
  await rm(stage, { recursive: true, force: true });
}
