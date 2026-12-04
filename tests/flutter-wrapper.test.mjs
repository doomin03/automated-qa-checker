import test from 'node:test';
import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {copyFileSync, existsSync, linkSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join, resolve} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';

const repo = fileURLToPath(new URL('../', import.meta.url));

test('Flutter wrapper fails explicitly when SDK is absent instead of a successful placeholder',t=>{
 const missing=mkdtempSync(join(tmpdir(),'qa-missing-flutter-'));
 t.after(() => rmSync(missing, {recursive: true, force: true}));
 const run=spawnSync(process.execPath,['scripts/flutter.mjs','analyze'],{cwd:repo,env:{...process.env,FLUTTER_SDK:missing},encoding:'utf8',windowsHide:true});
 assert.equal(run.status,1);assert.match(run.stderr,/Flutter 3\.47\.5 SDK/);
});

// The mock SDK starts the same executable for every role, including a process
// outside the wrapper's tree. Cleanup is signalled through this run's directory.
const fixture = `
const {spawn} = require('node:child_process');
const {existsSync, renameSync, writeFileSync} = require('node:fs');
const {join} = require('node:path');
const folder = process.env.QA_TEST_LIFETIME_DIR;
const role = process.env.QA_TEST_LIFETIME_ROLE;
const path = join(folder, role + '.json');
writeFileSync(path + '.tmp', JSON.stringify({pid: process.pid, cwd: process.cwd(), args: process.argv.slice(2)}));
renameSync(path + '.tmp', path);
const next = {root: 'worker', worker: 'leaf'}[role];
if (next) {
  spawn(process.execPath, [__filename], {
    stdio: 'ignore', windowsHide: true, env: {...process.env, QA_TEST_LIFETIME_ROLE: next},
  }).unref();
}
setInterval(() => {
  if (existsSync(join(folder, 'stop-fixture'))) process.exit(0);
  if (role === 'root' && existsSync(join(folder, 'finish-root'))) {
    process.exit(Number(process.env.QA_TEST_LIFETIME_CODE));
  }
}, 25);
setTimeout(() => process.exit(91), 60_000);
`;

async function waitFor(check, message, timeout = 12_000) {
  const deadline = Date.now() + timeout;
  while (!check()) {
    if (Date.now() >= deadline) assert.fail(message());
    await delay(30);
  }
}

function alive(pid) {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    if (error.code === 'ESRCH') return false;
    throw error;
  }
}

test('Windows Flutter wrappers reap only their own process tree', {skip: process.platform !== 'win32'}, async t => {
  const sdk = mkdtempSync(join(tmpdir(), 'qa-flutter-한글 공간-'));
  t.after(() => rmSync(sdk, {recursive:true, force:true, maxRetries:12, retryDelay:100}));
  const dart = join(sdk, 'bin/cache/dart-sdk/bin/dart.exe');
  const snapshot = join(sdk, 'bin/cache/flutter_tools.snapshot');
  mkdirSync(dirname(dart), {recursive:true});
  try {
    linkSync(process.execPath, dart);
  } catch (error) {
    if (!['EXDEV', 'EPERM', 'EACCES', 'ENOTSUP'].includes(error.code)) throw error;
    copyFileSync(process.execPath, dart);
  }
  writeFileSync(snapshot, fixture);

  for (const [name, integration, force, code] of [
    ['test returns success', false, false, 0],
    ['integration preserves failure', true, false, 23],
    ['test launcher forcibly stopped', false, true, 0],
    ['integration launcher forcibly stopped', true, true, 0],
  ]) {
    await t.test(name, async () => {
      const folder = mkdtempSync(join(sdk, 'run-'));
      const env = {...process.env, FLUTTER_SDK:sdk, QA_TEST_LIFETIME_DIR:folder, QA_TEST_LIFETIME_CODE:String(code)};
      const args = integration
        ? ['integration_test/화면 QA 확인.dart']
        : [...(force ? ['--device-id', 'windows'] : []), 'test', '--name', '한글 "리뷰" & 입력', '--dart-define=PATH=C:\\QA 폴더\\', ''];
      const other = spawn(dart, [snapshot], {env:{...env, QA_TEST_LIFETIME_ROLE:'independent'}, stdio:'ignore', windowsHide:true});
      const script = integration ? 'scripts/flutter-integration.mjs' : 'scripts/flutter.mjs';
      const wrapper = spawn(process.execPath, [script, ...args], {
        cwd:repo, env:{...env, QA_TEST_LIFETIME_ROLE:'root'}, stdio:['ignore','ignore','pipe'], windowsHide:true,
      });
      let diagnostics = '';
      wrapper.stderr.setEncoding('utf8').on('data', text => { diagnostics += text; });
      const exited = child => child.exitCode !== null || child.signalCode !== null;
      const marker = role => join(folder, role + '.json');
      const roles = ['root','worker','leaf','independent'];
      try {
        await waitFor(() => {
          assert.ok(!exited(wrapper), 'Wrapper exited before the tree was ready. ' + diagnostics);
          return roles.every(role => existsSync(marker(role)));
        }, () => 'Timed out waiting for the fixture. ' + diagnostics, 25_000);
        const [root, worker, leaf, independent] = roles.map(role => JSON.parse(readFileSync(marker(role),'utf8')));
        assert.equal(independent.pid, other.pid);
        assert.equal(resolve(root.cwd), resolve(repo, 'apps/app'));
        if (integration) {
          assert.deepEqual(root.args.slice(0,4), ['test', args[0], '-d', 'windows']);
          assert.equal(root.args.length, 5);
          assert.ok(root.args[4].startsWith('--dart-define=QA_REPO='));
          assert.equal(resolve(root.args[4].slice('--dart-define=QA_REPO='.length)), resolve(repo));
        } else {
          assert.deepEqual(root.args, args);
        }
        if (force) assert.equal(wrapper.kill('SIGKILL'), true);
        else writeFileSync(join(folder, 'finish-root'), '');
        await waitFor(() => exited(wrapper), () => 'Wrapper did not exit. ' + diagnostics);
        if (!force) assert.equal(wrapper.exitCode, code, diagnostics);
        await waitFor(() => [root,worker,leaf].every(process => !alive(process.pid)), () => 'An owned process survived: ' +
          [root,worker,leaf].filter(process => alive(process.pid)).map(process => process.pid).join(', '));
        assert.ok(alive(other.pid), 'An independent process was terminated');
      } finally {
        writeFileSync(join(folder, 'stop-fixture'), '');
        if (!exited(wrapper)) wrapper.kill('SIGKILL');
        await waitFor(() => exited(wrapper) && exited(other) && roles.every(role => {
          return !existsSync(marker(role)) || !alive(JSON.parse(readFileSync(marker(role), 'utf8')).pid);
        }), () => 'Fixture teardown did not finish');
      }
    });
  }
});
