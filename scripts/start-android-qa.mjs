import { spawn, spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { once } from 'node:events';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';

const root = fileURLToPath(new URL('../', import.meta.url));
const tools = path.join(root, '.local', 'android-tools');
const desktop = path.join(root, 'apps/app/build/windows/x64/runner/Release/automated_qa_desktop.exe');
const appium = path.join(tools, 'node_modules/appium/index.js');
const env = process.env;
const sdk = [env.ANDROID_HOME, env.ANDROID_SDK_ROOT, path.join(env.LOCALAPPDATA || '', 'Android/Sdk')]
  .find(dir => dir && existsSync(path.join(dir, 'platform-tools/adb.exe'))) || '';
const java = [path.join(env.ProgramFiles || 'C:/Program Files', 'Android/Android Studio/jbr'), env.JAVA_HOME]
  .find(dir => dir && existsSync(path.join(dir, 'bin/java.exe'))) || '';
const childEnv = { ...env, ANDROID_HOME: sdk, JAVA_HOME: java, APPIUM_HOME: tools };
const pathKey = Object.keys(env).find(key => key.toUpperCase() === 'PATH') || 'PATH';
childEnv[pathKey] = [path.join(sdk, 'platform-tools'), path.join(java, 'bin'), env[pathKey]].join(path.delimiter);
const checkOnly = process.argv.slice(2).includes('--check');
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
  return data.value.ready === true;
}

async function run() {
  for (const file of [desktop, appium, path.join(sdk, 'platform-tools/adb.exe'), path.join(java, 'bin/java.exe')]) {
    if (!existsSync(file)) throw new Error('필요한 파일을 찾지 못했습니다. ' + file);
  }
  const assets = path.join(path.dirname(desktop), 'data/flutter_assets/assets');
  const receipt = JSON.parse(readFileSync(path.join(assets, 'desktop-installation.json'), 'utf8'));
  const pin = JSON.parse(readFileSync(path.join(root, 'apps/app/assets/desktop-engine-runtime.json'), 'utf8'));
  const cli = path.join(root, '.local/desktop-engine', pin.engineVersion, pin.sha256, 'node_modules/automated-qa-engine', pin.entrypoint);
  if (receipt.sha256 !== pin.sha256 || receipt.engineVersion !== pin.engineVersion || !receipt.cliPath ||
      path.resolve(receipt.cliPath) !== path.resolve(cli) || !receipt.nodePath || !existsSync(receipt.nodePath)) {
    throw new Error('Windows 빌드에 현재 엔진 설치 기록이 없습니다. 엔진 설치 후 Release 앱을 다시 빌드하세요.');
  }
  const version = spawnSync(receipt.nodePath, [cli, '--version'], { encoding: 'utf8', windowsHide: true, timeout: 10000 });
  if (version.status !== 0 || JSON.parse(version.stdout || '{}').engineVersion !== pin.engineVersion) {
    throw new Error('제품 엔진 버전을 확인할 수 없습니다. 설치 기록을 확인하세요.');
  }
  console.log('QA Engine ' + pin.engineVersion);
  if (!await ready()) {
    server = spawn(process.execPath, [appium, '--address', '127.0.0.1', '--port', '4723'], {
      cwd: tools, env: childEnv, stdio: ['ignore', 'inherit', 'inherit'], windowsHide: true,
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
}
