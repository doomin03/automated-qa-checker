import { spawn, spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { once } from 'node:events';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { ownWindowsProcessTree } from './lib/windows-process-job.mjs';
import { prepareAndroidTools } from './lib/android-tool-bundle.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const portable = existsSync(path.join(root, 'automated_qa_desktop.exe'));
const desktop = path.join(root, portable ? '' : 'apps/app/build/windows/x64/runner/Release', 'automated_qa_desktop.exe');
const env = process.env;
const sdk = [env.ANDROID_HOME, env.ANDROID_SDK_ROOT, path.join(env.LOCALAPPDATA || '', 'Android/Sdk')]
  .find(dir => dir && existsSync(path.join(dir, 'platform-tools/adb.exe'))) || '';
const java = [path.join(env.ProgramFiles || 'C:/Program Files', 'Android/Android Studio/jbr'), env.JAVA_HOME]
  .find(dir => dir && existsSync(path.join(dir, 'bin/java.exe'))) || '';
const childEnv = { ...env, ANDROID_HOME: sdk, ANDROID_SDK_ROOT: sdk, JAVA_HOME: java };
const pathKey = Object.keys(env).find(key => key.toUpperCase() === 'PATH') || 'PATH';
childEnv[pathKey] = [path.join(sdk, 'platform-tools'), path.join(java, 'bin'), path.dirname(process.execPath), env[pathKey]].join(path.delimiter);
const checkOnly = process.argv.slice(2).includes('--check');
const serveOnly = process.argv[2] === '--serve-stdio';
let server;

async function ready() {
  let res;
  try {
    res = await fetch('http://127.0.0.1:4723/status', { signal: AbortSignal.timeout(1200), redirect: 'error' });
  } catch (error) {
    if (error.cause?.code === 'ECONNREFUSED') return false;
    throw new Error('Appium 4723 포트에 연결할 수 없습니다. ' + error.message);
  }
  const data = await res.json().catch(() => null);
  if (!res.ok || data?.value?.build?.version !== '4.0.2') {
    throw new Error('4723 포트의 서버가 준비한 Appium 4.0.2와 다릅니다. 실행 중인 서버를 확인하세요.');
  }
  if (data.value.ready !== true) throw new Error('4723 포트의 Appium이 아직 준비되지 않았습니다. 잠시 뒤 다시 실행하세요.');
  return true;
}

function verifiedDesktopNode() {
  if (!existsSync(desktop)) throw new Error('Windows 배포 앱을 찾지 못했습니다. ' + desktop);
  const assets = path.join(path.dirname(desktop), 'data/flutter_assets/assets');
  const receipt = JSON.parse(readFileSync(path.join(assets, 'desktop-installation.json'), 'utf8'));
  const pin = JSON.parse(readFileSync(path.join(assets, 'desktop-engine-runtime.json'), 'utf8'));
  const cli = portable
    ? path.join(root, 'runtime/engine/node_modules', pin.packageName, pin.entrypoint)
    : path.join(root, '.local/desktop-engine', pin.engineVersion, pin.sha256, 'node_modules', pin.packageName, pin.entrypoint);
  const node = portable ? path.join(root, 'runtime/node/node.exe') : receipt.nodePath;
  if (receipt.sha256 !== pin.sha256 || receipt.engineVersion !== pin.engineVersion || !node || !existsSync(node) ||
      (portable ? receipt.portable !== true : !receipt.cliPath || path.resolve(receipt.cliPath) !== path.resolve(cli))) {
    throw new Error('Windows 빌드에 현재 엔진 설치 기록이 없습니다. 엔진 설치 후 Release 앱을 다시 빌드하세요.');
  }
  const version = spawnSync(node, [cli, '--version'], { encoding: 'utf8', windowsHide: true, timeout: 10000 });
  if (version.status !== 0 || JSON.parse(version.stdout || '{}').engineVersion !== pin.engineVersion) {
    throw new Error('제품 엔진 버전을 확인할 수 없습니다. 설치 기록을 확인하세요.');
  }
  console.log('QA Engine ' + pin.engineVersion);
  return node;
}

async function run() {
  ownWindowsProcessTree();
  if (serveOnly) {
    // A crashed or closed Checker also closes this pipe and its Windows Job.
    process.stdin.on('end', () => process.exit(0));
    process.stdin.on('error', () => process.exit(1));
    process.stdin.resume();
  }
  const node = serveOnly ? process.execPath : verifiedDesktopNode();
  if (!await ready()) {
    if (!sdk) throw new Error('Android SDK Platform-Tools를 설치하고 ANDROID_HOME에 SDK 폴더를 지정하세요.');
    if (!java) throw new Error('Android Studio의 JBR 또는 JDK가 필요합니다. JAVA_HOME을 확인하세요.');
    const tools = portable ? await prepareAndroidTools(path.join(root, 'tools'), env.LOCALAPPDATA) : path.join(root, '.local', 'android-tools');
    const appium = path.join(tools, 'node_modules/appium/index.js');
    if (!existsSync(appium)) throw new Error('Appium 설치를 확인하세요. ' + appium);
    childEnv.APPIUM_HOME = tools;
    server = spawn(node, [appium, '--address', '127.0.0.1', '--port', '4723'], {
      cwd: tools, env: childEnv, stdio: serveOnly ? 'ignore' : ['ignore', 'inherit', 'inherit'], windowsHide: true,
    });
    let failed;
    server.on('error', error => { failed = error; });
    let started = false;
    for (let attempt = 0; attempt < 60; attempt++) {
      await delay(500);
      if (failed) throw failed;
      if (server.exitCode !== null) throw new Error('Appium 시작 실패. 위의 서버 로그를 확인하세요.');
      if (await ready()) { started = true; break; }
    }
    if (!started) throw new Error('30초 안에 Appium이 준비되지 않았습니다.');
  }
  if (serveOnly) {
    console.log('CHECKER_APPIUM_READY');
    // Keep the owned server in this job until stdin closes.
    if (server) await once(server, 'exit');
    process.stdin.pause();
    return;
  }
  console.log('Appium 4.0.2 준비 완료 · http://127.0.0.1:4723');
  if (checkOnly) return;
  const app = spawn(desktop, [], { cwd: root, env: childEnv, stdio: 'inherit' });
  const [code] = await once(app, 'exit');
  if (code !== 0) throw new Error('데스크톱 종료 코드 ' + code);
}

function stopServer() { if (server && server.exitCode === null) server.kill(); }
process.on('exit', stopServer);
process.on('SIGINT', () => process.exit(130));
try {
  await run();
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
} finally {
  stopServer();
  if (serveOnly) process.stdin.destroy();
}
