import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { PlatformClient } from '../../../packages/api-client/dist/index.js';
import { root, runtimePaths, guardRegisteredRuntime } from './server-runtime.mjs';

const project = 'demo', packageId = 'manual-receive-example', version = '1.0.0';
const identityFile = join(root, '.local/platform-identities.json');
const { engineCli, engineManifest } = runtimePaths({});
const dataDir = join(root, '.local/platform-alpha10-data');
const prepare = process.argv[2] === '--prepare';
if (process.env.NODE_ENV === 'production' || (process.argv.length > 2 && !prepare)) {
  throw new Error('Use this local demo with no arguments, or --prepare.');
}
const identitiesJson = await readFile(identityFile, 'utf8');
await guardRegisteredRuntime(dataDir, engineManifest);
const server = spawn(process.execPath, [join(root, 'apps/server/dist/src/main.js')], {
  windowsHide: true, stdio: ['ignore', prepare ? 'pipe' : 'inherit', 'inherit'],
  env: { ...process.env, HOST: '127.0.0.1', PORT: prepare ? '0' : '4319',
    NODE_ENV: 'development', QA_AUTH_MODE: 'local', QA_IDENTITY_STORAGE: 'provisioned',
    QA_DATA_DIR: dataDir, QA_ENGINE_MANIFEST: engineManifest, QA_ENGINE_CLI: engineCli,
    QA_LOCAL_IDENTITIES_JSON: identitiesJson, CORS_ORIGINS: 'http://127.0.0.1:4318',
  },
});
const closed = once(server, 'close');
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.kill());

async function publish(origin) {
  const seed = JSON.parse(identitiesJson);
  const forActor = id => {
    const token = seed.users.find(user => user.id === id && user.active)?.token;
    assert(token, 'Expected local demo identity missing: ' + id);
    return new PlatformClient(origin, token);
  };
  const author = forActor('author'), reviewer = forActor('reviewer');
  try {
    const xml = await readFile(join(root,
      '.local/engine-server-alpha10/node_modules/automated-qa-engine/contracts/releases/qa-blueprint-0.1.0-alpha.10.xml'), 'utf8');
    const hash = createHash('sha256').update(xml).digest('hex');
    let cursor, published;
    do {
      const page = await author.versions(project, { packageId, limit: 100, cursor });
      published = page.items.find(row => row.version === version);
      cursor = page.nextCursor;
    } while (!published && cursor);
    if (!published) {
      let draft;
      cursor = undefined;
      do {
        const page = await author.drafts(project, { limit: 100, cursor });
        draft = page.items.find(row => row.packageId === packageId && row.sha256 === hash &&
          row.authorId === 'author' && ['draft', 'reviewed'].includes(row.state));
        cursor = page.nextCursor;
      } while (!draft && cursor);
      draft ??= await author.createDraft(project, {
        packageId, title: 'QA 수신 연습 · 엔진 공식 예제', xml, dependencies: [],
      });
      if (draft.state === 'draft') await reviewer.reviewDraft(project, draft.id);
      published = await author.publishDraft(project, draft.id, version, 'demo-publish-' + draft.id);
    }
    const checked = await author.version(project, published.id);
    assert.equal(checked.sha256, hash, 'Existing demo version uses different XML');
    assert.equal(checked.xml, xml, 'Published bytes differ from the packaged example');
    console.log(JSON.stringify({ project, packageId, version, id: checked.id, sha256: hash, engine: '0.1.0-alpha.10' }));
  } finally {
    author.close();
    reviewer.close();
  }
}

if (prepare) {
  const lines = createInterface({ input: server.stdout });
  let deadline;
  try {
    const origin = await Promise.race([
      new Promise((done, reject) => {
        deadline = setTimeout(() => reject(new Error('Local API did not start')), 30000);
        lines.on('line', line => {
          try { const value = JSON.parse(line); if (value.event === 'listening') done(value.url); } catch {}
        });
      }),
      closed.then(() => { throw new Error('Local API exited before preparing the fixture'); }),
    ]);
    const url = new URL(origin);
    assert.equal(url.hostname, '127.0.0.1');
    await publish(url.origin);
  } finally {
    clearTimeout(deadline);
    lines.close();
    if (server.exitCode === null) server.kill();
    await closed;
  }
} else {
  const [code] = await closed;
  process.exitCode = code ?? 0;
}
