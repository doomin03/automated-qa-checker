import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { root, runtimePaths } from '../scripts/server-runtime.mjs';

const legacy = {
  engineCli: join(root, '.local/engine/node_modules/automated-qa-engine/packages/cli/aqa.mjs'),
  engineManifest: join(root, 'apps/app/assets/engine-runtime.json'),
};

// Tests can target a specific verified pair. Older checkouts also have a separate legacy installation.
export const fixtureRuntime = process.env.QA_ENGINE_CLI || process.env.QA_ENGINE_MANIFEST || !existsSync(legacy.engineCli)
  ? runtimePaths()
  : legacy;
