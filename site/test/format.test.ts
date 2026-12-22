import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  escapeLike,
  formatCount,
  normalizeSearchQuery,
  packageNoun,
  percentage,
  provenanceLabel,
  repositoryLabel,
  safeHttpsUrl,
  searchResultSummary,
  shortDate,
  unreleasedNote,
  utcStamp,
  urlHostname,
} from '../src/lib/format.ts';
import { registrySite } from '../src/lib/registries.ts';

test('percentage matches the engine semantics, including decimal halfway values', () => {
  assert.equal(percentage(96, 1000), 9.6);
  assert.equal(percentage(1, 0), 0.0);
  assert.equal(percentage(255, 10000), 2.6); // Ruby Float#round(1) on 2.55
  assert.equal(percentage(664, 104654), 0.6);
});

test('unreleasedNote dates the cutoff per registry and disappears when nothing is excluded', () => {
  assert.equal(
    unreleasedNote(registrySite('rubygems'), 1266),
    '1,266 tracked gems have no non-yanked release since Nov 14, 2024, when RubyGems.org added attestation support.',
  );
  assert.equal(
    unreleasedNote(registrySite('cratesio'), 1),
    '1 tracked crate has no non-yanked release since Jul 4, 2025, when crates.io added trusted-publisher metadata.',
  );
  assert.equal(unreleasedNote(registrySite('rubygems'), 0), null);
});

test('formatCount groups thousands', () => {
  assert.equal(formatCount(104654), '104,654');
  assert.equal(formatCount(null), '0');
});

test('escapeLike neutralizes LIKE metacharacters', () => {
  assert.equal(escapeLike('rack%'), 'rack\\%');
  assert.equal(escapeLike('a_b'), 'a\\_b');
  assert.equal(escapeLike('back\\slash'), 'back\\\\slash');
  assert.equal(escapeLike('plain'), 'plain');
});

test('safeHttpsUrl admits only absolute https with a host and no userinfo', () => {
  const ok = 'https://github.com/sigstore/sigstore-ruby';
  assert.equal(safeHttpsUrl(ok), ok);
  for (const bad of [
    'javascript:alert(1)',
    'data:text/html;base64,PGI+',
    '//evil.example/x',
    'http://github.com/x/y',
    'https://user:secret@github.com/x',
    'not a url at all',
    null,
    '',
  ]) {
    assert.equal(safeHttpsUrl(bad), null, `expected ${JSON.stringify(bad)} to be rejected`);
  }
});

test('shortDate renders exporter timestamps and bare dates in UTC', () => {
  assert.equal(shortDate('2026-08-14 17:01:13.653421'), 'Aug 14, 2026');
  assert.equal(shortDate('2026-08-14'), 'Aug 14, 2026');
  assert.equal(shortDate('2026-08-14 23:59:59'), 'Aug 14, 2026'); // no TZ drift
  assert.equal(shortDate(null), '');
});

test('utcStamp renders exporter timestamps as minute-precision UTC', () => {
  assert.equal(utcStamp('2026-08-15 03:19:38.318811'), '2026-08-15 03:19 UTC');
  assert.equal(utcStamp(null), null);
  assert.equal(utcStamp('not a time'), null);
});

test('packageNoun follows the registry slug', () => {
  assert.equal(packageNoun('rubygems', 1), 'gem');
  assert.equal(packageNoun('rubygems', 2), 'gems');
  assert.equal(packageNoun('cratesio', 1), 'crate');
  assert.equal(packageNoun(undefined, 2), 'packages');
});

test('searchResultSummary keeps the registry name and sentence punctuation together', () => {
  assert.equal(
    searchResultSummary('rubygems', 'RubyGems.org', 12),
    'Showing 12 matching tracked gems in RubyGems.org.',
  );
  assert.equal(
    searchResultSummary('rubygems', 'RubyGems.org', 50, 222),
    'Showing 50 of 222 matching tracked gems in RubyGems.org.',
  );
});

test('normalizeSearchQuery trims and bounds user-controlled search work', () => {
  assert.equal(normalizeSearchQuery('  rack  '), 'rack');
  assert.equal(normalizeSearchQuery('x'.repeat(101)), 'x'.repeat(100));
  assert.equal(normalizeSearchQuery(null), '');
});

test('provenanceLabel names the signal per kind', () => {
  assert.equal(provenanceLabel('sigstore_attestation'), 'Sigstore');
  assert.equal(provenanceLabel('trustpub_metadata'), 'Trusted publisher');
  assert.equal(provenanceLabel('digital_attestation'), 'Digital attestation');
  assert.equal(provenanceLabel(null), 'Provenance');
});

test('repositoryLabel shortens repository URLs for link text', () => {
  assert.equal(repositoryLabel('https://github.com/ruby/psych'), 'github.com/ruby/psych');
  assert.equal(repositoryLabel('https://github.com/ruby/psych.git'), 'github.com/ruby/psych');
  assert.equal(repositoryLabel('not a url'), 'not a url');
  assert.equal(urlHostname('https://github.com/ruby/psych'), 'github.com');
  assert.equal(urlHostname('not a url'), 'not a url');
});
