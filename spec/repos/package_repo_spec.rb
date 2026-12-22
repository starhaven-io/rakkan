# frozen_string_literal: true

RSpec.describe Rakkan::Repos::PackageRepo, :db do
  subject(:repo) { Hanami.app["repos.package_repo"] }

  let(:registry) { create_registry! }

  describe "#find" do
    it "returns the package struct or nil" do
      create_package!(registry, name: "rack")

      expect(repo.find(registry.id, "rack")).to have_attributes(name: "rack")
      expect(repo.find(registry.id, "nope")).to be_nil
    end
  end

  describe "#recompute_first_provenant_at" do
    let(:provenance) { { provenance_kind: "sigstore_attestation", attestation_count: 1 } }

    it "dates adoption from the earliest non-yanked release with provenance" do
      pkg = create_package!(registry, name: "psych")
      create_version!(pkg, number: "5.0.0", published_at: Time.utc(2025, 1, 1))
      create_version!(pkg, number: "5.1.0", published_at: Time.utc(2025, 2, 1), provenance:, yanked: true)
      create_version!(pkg, number: "5.2.0", published_at: Time.utc(2025, 3, 1), provenance:)
      create_version!(pkg, number: "5.3.0", published_at: Time.utc(2025, 4, 1), provenance:)

      repo.recompute_first_provenant_at(registry.id)

      expect(repo.find(registry.id, "psych").first_provenant_at.to_time).to eq(Time.utc(2025, 3, 1))
    end

    it "clears a package with no counted release and leaves other registries alone" do
      stale = Time.utc(2025, 1, 1)
      other = create_registry!(name: "cratesish")
      create_package!(registry, name: "psych", first_provenant_at: stale)
      create_package!(other, name: "serde", first_provenant_at: stale)

      repo.recompute_first_provenant_at(registry.id)

      expect(repo.find(registry.id, "psych").first_provenant_at).to be_nil
      expect(repo.find(other.id, "serde").first_provenant_at.to_time).to eq(stale)
    end
  end
end
