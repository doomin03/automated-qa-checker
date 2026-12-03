import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import { mkdtemp, mkdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { chromium } from 'playwright';
import { AppModule } from '../apps/server/dist/src/app.module.js';
import { configureApp } from '../apps/server/dist/src/config/configure-app.js';
import { PlatformService } from '../apps/server/dist/src/modules/platform/platform.service.js';
import { fixtureRuntime } from '../apps/server/test/runtime-fixture.mjs';
import { PlatformClient } from '../packages/api-client/dist/index.js';

const requireServer = createRequire(new URL('../apps/server/package.json', import.meta.url));
const { NestFactory } = requireServer('@nestjs/core');

async function serveWeb(t) {
  const web = spawn(process.execPath, ['apps/web/scripts/serve.mjs'], {
    env: { ...process.env, PORT: '0' }, stdio: ['ignore', 'pipe', 'pipe'], windowsHide: true,
  });
  web.stderr.resume();
  t.after(() => { if (web.exitCode === null) web.kill(); });
  const [first] = await Promise.race([
    once(web.stdout, 'data'),
    once(web, 'exit').then(() => { throw new Error('Build apps/web before running this test'); }),
  ]);
  return JSON.parse(first.toString()).url;
}

const ids = ['admin', 'manager', 'candidate', 'reader', 'inactive',
  ...Array.from({ length: 18 }, (_, i) => 'member' + i)];
const tokens = Object.fromEntries(ids.map(id => [id, randomUUID()]));
const seed = {
  users: ids.map(id => ({ id, token: tokens[id], active: id !== 'inactive' })),
  projects: [{ id: 'qa', name: 'QA' }, ...Array.from({ length: 100 }, (_, i) => ({ id: 'extra' + i, name: 'Project ' + i }))],
  memberships: ids.map(userId => ({ projectId: 'qa', userId,
    role: ({ admin: 'system_admin', manager: 'qa_manager', candidate: 'qa_tester' })[userId] ?? 'viewer' })),
};
seed.memberships.push(...seed.projects.slice(1).map(project => ({ projectId: project.id, userId: 'reader', role: 'viewer' })));

async function directoryServer(t, webOrigin, mode) {
  const dir = await mkdtemp(join(tmpdir(), 'qa-directory-ui-'));
  const app = await NestFactory.create(AppModule, { logger: false });
  t.after(async () => { await app.close(); await rm(dir, { recursive: true, force: true }); });
  configureApp(app, () => {}, [webOrigin], false);
  await app.get(PlatformService).start({ ...fixtureRuntime, mode: 'test', identities: seed, dataDir: dir, identityStorage: mode });
  await app.listen(0, '127.0.0.1');
  return app.getUrl();
}

test('A07 web manages project roles, rejects stale edits and respects storage mode', { timeout: 60000 }, async t => {
  const web = await serveWeb(t);
  const managed = await directoryServer(t, web, 'managed');
  const provisioned = await directoryServer(t, web, 'provisioned');
  const client = new PlatformClient(managed, tokens.admin);
  t.after(() => client.close());
  const browser = await chromium.launch();
  t.after(() => browser.close());
  const page = await browser.newPage({ viewport: { width: 1100, height: 850 } });
  const jsErrors = [];
  page.on('pageerror', error => jsErrors.push(error.message));
  await page.goto(web + '/qa/shared');
  const shared = page.getByRole('region', { name: '공용 시나리오 서버' });
  const admin = page.getByRole('region', { name: '프로젝트 사용자 관리' });
  const toggle = page.getByRole('button', { name: '프로젝트 사용자 관리', exact: true });
  const edit = admin.getByRole('button', { name: 'candidate 역할 변경', exact: true });
  const save = admin.getByRole('button', { name: '역할 변경 저장' });

  async function connect(origin, id, project = 'qa') {
    await shared.getByLabel('공유 서버 주소', { exact: true }).fill(origin);
    await shared.getByLabel('공유 사용자 token', { exact: true }).fill(tokens[id]);
    await shared.getByLabel('공유 프로젝트', { exact: true }).fill(project);
    await shared.getByRole('button', { name: '공유 연결', exact: true }).click();
    await shared.getByRole('status').filter({ hasText: id + ' · 프로젝트 ' + project }).waitFor({ timeout: 7000 });
  }
  await connect(managed, 'manager');
  await toggle.click();
  await edit.waitFor();
  assert.equal(await admin.getByRole('button', { name: 'admin 역할 변경' }).count(), 0);
  assert.equal(await admin.getByRole('button', { name: 'manager 역할 변경' }).count(), 0);
  await admin.getByRole('cell', { name: '비활성' }).waitFor();
  await admin.getByRole('button', { name: '사용자 더 보기' }).click();
  await admin.getByRole('rowheader', { name: 'member17', exact: true }).waitFor();
  await edit.click();
  const role = admin.getByRole('combobox', { name: '새 역할' });
  assert.equal(await role.getByRole('option', { name: 'QA 관리자' }).count(), 0);
  await role.selectOption('qa_editor');
  await save.click();
  await admin.getByRole('status').filter({ hasText: '저장했습니다' }).waitFor();
  const actual = await client.managedUsers('qa');
  assert.equal(actual.items.find(row => row.userId === 'candidate').role, 'qa_editor');

  await edit.click();
  await role.selectOption('qa_tester');
  await client.updateMemberRole('qa', 'candidate', { role: 'viewer', membershipRevision: 1 });
  await save.click();
  await admin.getByRole('alert').filter({ hasText: '목록을 새로 고쳐' }).waitFor();
  assert.equal(await admin.getByRole('table').count(), 0);
  await admin.getByRole('button', { name: '사용자 목록 새로 고침' }).click();
  await admin.getByRole('row', { name: 'candidate 활성 열람자 candidate 역할 변경' }).waitFor();
  await mkdir('artifacts/administration', { recursive: true });
  await admin.screenshot({ path: resolve('artifacts/administration/web-directory.png') });
  await client.updateMemberRole('qa', 'manager', { role: 'viewer', membershipRevision: 0 });
  await admin.getByRole('button', { name: '사용자 목록 새로 고침' }).click();
  await shared.getByRole('alert').filter({ hasText: '권한' }).waitFor();
  assert.equal(await toggle.count(), 0);
  assert.equal(await shared.getByRole('heading', { name: '감사 기록' }).count(), 0);
  assert.equal(await admin.getByRole('table').count(), 0);

  await connect(managed, 'reader');
  assert.equal(await toggle.count(), 0);
  await connect(managed, 'reader', 'extra99');
  assert.equal(await shared.getByRole('button', { name: '현재 XML 초안 저장' }).count(), 0);
  await connect(provisioned, 'admin');
  await toggle.click();
  await admin.getByText('읽기 전용 · 서버 구성으로 관리').waitFor();
  assert.equal(await edit.count(), 0);
  await page.setViewportSize({ width: 385, height: 780 });
  assert(await admin.evaluate(el => el.getBoundingClientRect().width <= innerWidth));
  assert.deepEqual(jsErrors, []);
});
