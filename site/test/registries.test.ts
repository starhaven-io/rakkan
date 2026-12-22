import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import { REGISTRY_SLUGS, registrySite, registrySlugForPath } from '../src/lib/registries.ts';

test('registry route families preserve RubyGems URLs and scope crates.io URLs', () => {
  const rubygems = registrySite('rubygems');
  const cratesio = registrySite('cratesio');

  assert.deepEqual(REGISTRY_SLUGS, ['rubygems', 'cratesio']);
  assert.deepEqual(
    [rubygems.overviewPath, rubygems.packagesPath, rubygems.searchPath, rubygems.packagePath('rack')],
    ['/', '/packages', '/search', '/packages/rack'],
  );
  assert.deepEqual(
    [cratesio.overviewPath, cratesio.packagesPath, cratesio.searchPath, cratesio.packagePath('serde')],
    ['/cratesio', '/cratesio/packages', '/cratesio/search', '/cratesio/packages/serde'],
  );
});

test('route-owned package links encode canonical paths exactly once', () => {
  const rubygems = registrySite('rubygems');
  const cratesio = registrySite('cratesio');

  assert.equal(rubygems.packagePath('name with/slash'), '/packages/name%20with%2Fslash');
  assert.equal(rubygems.packageUrl('name with/slash'), 'https://rubygems.org/gems/name%20with%2Fslash');
  assert.equal(cratesio.packagePath('name with/slash'), '/cratesio/packages/name%20with%2Fslash');
  assert.equal(cratesio.packageUrl('name with/slash'), 'https://crates.io/crates/name%20with%2Fslash');
  assert.notEqual(rubygems.packagePath('scope/name'), '/packages/scope%252Fname');
});

test('registry-specific explanations describe the provenance signal and observation cadence', () => {
  const rubygems = registrySite('rubygems');
  const cratesio = registrySite('cratesio');

  assert.match(rubygems.adoptionDescription('gem'), /lower bound/);
  assert.match(rubygems.historyDescription, /UTC day/);
  assert.match(rubygems.releaseDescription, /Certificate-derived/);

  assert.match(cratesio.adoptionDescription('crate'), /trusted-publisher metadata/);
  assert.match(cratesio.historyDescription, /UTC day/);
  assert.match(cratesio.releaseDescription, /Trusted-publisher metadata/);
});

test('the crates.io provenance date matches the cutoff the engine settles versions with', () => {
  const adapter = readFileSync(new URL('../../slices/ingestion/adapters/cratesio.rb', import.meta.url), 'utf8');
  const [, year, month, day] = adapter.match(/PROVENANCE_AVAILABLE_SINCE = Time\.utc\((\d+), (\d+), (\d+)\)/) ?? [];

  assert.equal(
    registrySite('cratesio').provenanceAvailability.since,
    [year, month?.padStart(2, '0'), day?.padStart(2, '0')].join('-'),
  );
});

test('only the crates.io path segment selects crates.io context', () => {
  assert.equal(registrySlugForPath('/cratesio'), 'cratesio');
  assert.equal(registrySlugForPath('/cratesio/packages/serde'), 'cratesio');
  assert.equal(registrySlugForPath('/cratesioevil'), 'rubygems');
  assert.equal(registrySlugForPath('/packages/rack'), 'rubygems');
});
