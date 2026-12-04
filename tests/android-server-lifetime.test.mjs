import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

test('a rejected Appium startup exits with the Checker pipe still open', {
  skip: process.platform !== 'win32', timeout: 12000,
}, async t => {
  const listener = createServer((_request, response) => {
    response.end(JSON.stringify({ value: { ready: true, build: { version: 'different' } } }));
  });
  try {
    listener.listen(4723, '127.0.0.1');
    await once(listener, 'listening');
  } catch (error) {
    if (error.code === 'EADDRINUSE') return t.skip('existing local server');
    throw error;
  }
  t.after(() => listener.close());
  const script = fileURLToPath(new URL('../scripts/start-android-qa.mjs', import.meta.url));
  const child = spawn(process.execPath, [script, '--serve-stdio'], {
    stdio: ['pipe', 'ignore', 'ignore'], windowsHide: true,
  });
  t.after(() => { if (child.exitCode === null) child.kill(); });
  const [code] = await once(child, 'exit', { signal: AbortSignal.timeout(9000) });
  assert.equal(code, 1);
  assert.equal(listener.listening, true);
});
