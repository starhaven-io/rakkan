# frozen_string_literal: true

# Seeding and refreshing both recompute first_provenant_at, so a rule that
# differed between them would make adoption depend on which one ran last.
RSpec.describe "adoption date after seeding and refreshing", :db do
  let(:observed_at) { Time.utc(2026, 8, 10) }
  let(:provenance) { { provenance_kind: "sigstore_attestation", attestation_count: 1 } }
  let(:releases) do
    {
      "psych" => [
        { number: "5.0.0", published_at: Time.utc(2025, 1, 1) },
        { number: "5.1.0", published_at: Time.utc(2025, 2, 1), yanked: true, attested: true },
        { number: "5.2.0", published_at: Time.utc(2025, 3, 1), attested: true },
        { number: "5.3.0", published_at: Time.utc(2025, 4, 1), attested: true }
      ],
      "rack" => [{ number: "3.0.0", published_at: Time.utc(2025, 1, 1), yanked: true, attested: true }],
      "rake" => [{ number: "13.0.0", published_at: Time.utc(2025, 1, 1) }]
    }
  end
  let(:adapter) do
    instance_double(
      Ingestion::Adapters::Rubygems,
      registry_slug: "rubygems", display_name: "RubyGems.org", registry_url: "https://rubygems.org",
      seed_as_of: observed_at, provenance_seed_as_of: observed_at, provenance_available_since: nil,
      each_tracked_package: seed_packages.each, each_seed_version: seed_versions.each,
      each_seed_attestation: seed_attestations.each
    )
  end

  it "is the earliest non-yanked release with provenance either way" do
    Ingestion::Slice["operations.seed_from_dump"].call(adapter:)
    after_seed = adoption_dates

    packages.dataset.update(first_provenant_at: Time.utc(2000, 1, 1))
    Ingestion::Slice["operations.refresh_provenance"].call(adapter:)

    expect(after_seed).to eq("psych" => Time.utc(2025, 3, 1), "rack" => nil, "rake" => nil)
    expect(adoption_dates).to eq(after_seed)
  end

  def packages = Hanami.app["relations.packages"]

  def adoption_dates
    packages.to_a.to_h { |package| [package[:name], package[:first_provenant_at]&.to_time] }
  end

  def seed_packages
    releases.keys.map.with_index(1) do |name, rank|
      { name:, registry_ref: name, rank:, downloads_total: 1000 - rank }
    end
  end

  def seed_versions
    releases.flat_map do |name, versions|
      versions.map do |version|
        { registry_ref: "#{name}-#{version[:number]}", package_ref: name, platform: "ruby",
          prerelease: false, latest: false, yanked: false }.merge(version.except(:attested))
      end
    end
  end

  def seed_attestations
    releases.flat_map do |name, versions|
      versions.select { |version| version[:attested] }
              .map { |version| { version_ref: "#{name}-#{version[:number]}", provenance: } }
    end
  end
end
