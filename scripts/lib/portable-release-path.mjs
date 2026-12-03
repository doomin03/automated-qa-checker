import { resolve } from 'node:path';

export function portableReleaseOutput(root) {
  const name = process.env.QA_PORTABLE_RELEASE_ID ?? 'desktop-portable-alpha10';
  if (!/^[a-z0-9][a-z0-9-]{0,79}$/.test(name)) throw new Error('Invalid QA_PORTABLE_RELEASE_ID');
  return resolve(root, 'artifacts/releases', name);
}
