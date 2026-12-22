export const REGISTRY_SLUGS = ['rubygems', 'cratesio'] as const;

export type RegistrySlug = (typeof REGISTRY_SLUGS)[number];

// A release published before `since` cannot carry provenance on that registry.
// DATA_SOURCES.md records the evidence for each date.
export interface ProvenanceAvailability {
  since: string;
  event: string;
}

export interface RegistrySite {
  slug: RegistrySlug;
  overviewPath: string;
  packagesPath: string;
  searchPath: string;
  packagePath(name: string): string;
  packageUrl(name: string): string;
  adoptionDescription(noun: string): string;
  historyDescription: string;
  releaseDescription: string;
  provenanceAvailability: ProvenanceAvailability;
}

const sites: Record<RegistrySlug, RegistrySite> = {
  rubygems: {
    slug: 'rubygems',
    overviewPath: '/',
    packagesPath: '/packages',
    searchPath: '/search',
    packagePath: (name) => `/packages/${encodeURIComponent(name)}`,
    packageUrl: (name) => `https://rubygems.org/gems/${encodeURIComponent(name)}`,
    adoptionDescription: (noun) =>
      `Attestation presence is a lower bound: a ${noun} can be pushed by a trusted publisher without attestations.`,
    historyDescription: 'Up to one completed refresh observation per UTC day.',
    releaseDescription: 'Certificate-derived build identity per recorded version.',
    provenanceAvailability: { since: '2024-11-14', event: 'RubyGems.org added attestation support' },
  },
  cratesio: {
    slug: 'cratesio',
    overviewPath: '/cratesio',
    packagesPath: '/cratesio/packages',
    searchPath: '/cratesio/search',
    packagePath: (name) => `/cratesio/packages/${encodeURIComponent(name)}`,
    packageUrl: (name) => `https://crates.io/crates/${encodeURIComponent(name)}`,
    adoptionDescription: (noun) =>
      `A ${noun} counts as adopted when at least one tracked, non-yanked release reports trusted-publisher metadata from crates.io.`,
    historyDescription: 'Up to one completed refresh observation per UTC day.',
    releaseDescription: 'Trusted-publisher metadata per recorded version.',
    provenanceAvailability: { since: '2025-07-04', event: 'crates.io added trusted-publisher metadata' },
  },
};

export function registrySite(slug: RegistrySlug): RegistrySite {
  return sites[slug];
}

export function registrySlugForPath(pathname: string): RegistrySlug {
  return pathname === '/cratesio' || pathname.startsWith('/cratesio/') ? 'cratesio' : 'rubygems';
}
