import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import config from '../cloudflare.config.ts';

test('Wrangler D1 commands target the database the Worker binds', () => {
  const wrangler = readFileSync(new URL('../wrangler.jsonc', import.meta.url), 'utf8');
  const ids = [...wrangler.matchAll(/"database_id":\s*"([^"]+)"/g)].map((match) => match[1]);

  assert.deepEqual(ids, [config.worker.env.DB.id]);
});

test('the Worker is reachable only through its out-of-band custom domain', () => {
  assert.equal(config.worker.workersDev, false);
  assert.equal(config.worker.previewUrls, false);
  assert.equal(Object.hasOwn(config.worker, 'domains'), false);
});
