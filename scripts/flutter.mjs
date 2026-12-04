import {spawn, spawnSync} from 'node:child_process';
import {existsSync} from 'node:fs';
import {dirname, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const scripts = dirname(fileURLToPath(import.meta.url));
const root = resolve(scripts, '..');
const globalOptionsWithValue = new Set([
  '-d', '--device-id', '--debug-logs-dir', '--local-engine', '--local-engine-host',
  '--local-engine-src-path', '--local-web-sdk', '--packages', '--wrap-column',
]);

function isTestCommand(args) {
  for (let i = 0; i < args.length; i++) {
    if (globalOptionsWithValue.has(args[i])) i++;
    else if (!args[i].startsWith('-')) return args[i] === 'test';
  }
  return false;
}

export function runFlutter(args) {
  const sdk = process.env.FLUTTER_SDK || resolve(root, '../.tools/flutter-3.47.5');
  const windows = process.platform === 'win32';
  const dart = resolve(sdk, 'bin/cache/dart-sdk/bin', windows ? 'dart.exe' : 'dart');
  const snapshot = resolve(sdk, 'bin/cache/flutter_tools.snapshot');
  if (!existsSync(dart) || !existsSync(snapshot)) {
    console.error('Flutter 3.47.5 SDK가 없습니다. FLUTTER_SDK에 검증된 SDK 디렉터리를 지정하세요.');
    process.exitCode = 1;
    return;
  }

  const useJob = windows && isTestCommand(args);
  if (useJob) {
    const powershell = resolve(process.env.SystemRoot, 'System32/WindowsPowerShell/v1.0/powershell.exe');
    const registration = spawnSync(powershell, [
      '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
      resolve(scripts, 'lib/register-flutter-test-job.ps1'), String(process.pid),
    ], {stdio: 'inherit', windowsHide: true});
    if (registration.error || registration.status !== 0) {
      console.error('Windows 테스트 프로세스 그룹을 준비하지 못했습니다.', registration.error?.message ?? '');
      process.exitCode = 1;
      return;
    }
  }

  const child = spawn(dart, [snapshot, ...args], {
    cwd: resolve(root, 'apps/app'), env: {...process.env, FLUTTER_ROOT: sdk},
    stdio: 'inherit', windowsHide: true,
  });
  child.on('error', error => { console.error(error.message); process.exitCode = 1; });
  child.on('exit', code => { process.exitCode = code ?? 1; });
  for (const [signal, exitCode] of [['SIGINT', 130], ['SIGTERM', 143]]) {
    process.once(signal, () => {
      if (useJob) process.exit(exitCode);
      child.kill(signal);
    });
  }
}

if (import.meta.main) runFlutter(process.argv.slice(2));
