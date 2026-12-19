import { bindings, defineConfig } from 'cf/config';

export default defineConfig({
  worker: {
    name: 'rakkan',
    // Explicit nodejs_compat keeps the pre-migration runtime; dates from
    // 2026-08-04 enable it by default and are a separate behavior review.
    compatibilityDate: '2026-04-01',
    compatibilityFlags: ['nodejs_compat'],
    // The rakkan.dev custom domain is attached out-of-band: the deploy token
    // deliberately lacks zone permissions, so don't declare `domains` here.
    // Without domains, workers.dev would default to on.
    workersDev: false,
    previewUrls: false,
    env: {
      ASSETS: bindings.assets(),
      // Keep in step with wrangler.jsonc, which Wrangler's D1 commands read.
      DB: bindings.d1({ id: '202cf2d7-a048-48ea-bb59-9147226dab65' }),
    },
  },
});
