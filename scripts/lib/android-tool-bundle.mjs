import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { access, mkdir, mkdtemp, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';

const run = promisify(execFile);

export async function fileHash(file) {
  const hash = createHash('sha256');
  for await (const bytes of createReadStream(file)) hash.update(bytes);
  return hash.digest('hex');
}

// Appium writes its extension cache into APPIUM_HOME. Each release of the
// tools gets its own writable user directory, even on a read-only install.
export async function prepareAndroidTools(bundle, userDirectory) {
  const archive = join(bundle, 'android-tools.tgz');
  const sha = (await readFile(join(bundle, 'android-tools.sha256'), 'utf8')).trim();
  if (!/^[a-f0-9]{64}$/.test(sha)) throw new Error('Android 도구의 SHA-256 기록을 확인하세요.');
  const base = join(userDirectory, 'AutomatedQA', 'android-tools');
  const target = join(base, sha);
  async function installed() {
    try {
      const receipt = await readFile(join(target, 'installed.sha256'), 'utf8');
      await access(join(target, 'node_modules/appium/index.js'));
      await access(join(target, 'node_modules/appium-uiautomator2-driver/package.json'));
      return receipt === sha;
    } catch (error) {
      if (error.code === 'ENOENT') return false;
      throw error;
    }
  }
  if (await installed()) return target;
  if (await fileHash(archive) !== sha) throw new Error('Android 도구 압축 파일이 손상됐습니다. 배포 ZIP을 다시 받으세요.');
  await mkdir(base, { recursive: true });
  const staging = await mkdtemp(join(base, 'install-'));
  try {
    await run('tar.exe', ['-xzf', archive, '-C', staging], { windowsHide: true });
    for (const [name, version] of [['appium', '4.0.2'], ['appium-uiautomator2-driver', '10.4.2']]) {
      const pkg = JSON.parse(await readFile(join(staging, 'node_modules', name, 'package.json'), 'utf8'));
      if (pkg.version !== version) throw new Error('배포 Android 도구 버전이 일치하지 않습니다.');
    }
    await writeFile(join(staging, 'installed.sha256'), sha, { flag: 'wx' });
    try {
      await rename(staging, target);
    } catch (error) {
      if (!await installed()) throw error;
    }
    return target;
  } finally {
    await rm(staging, { recursive: true, force: true });
  }
}
