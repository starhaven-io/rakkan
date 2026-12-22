# frozen_string_literal: true

module Rakkan
  module Repos
    class PackageRepo < Rakkan::DB::Repo
      def find(registry_id, name)
        packages.where(registry_id:, name:).one
      end

      # The one definition of adoption: the earliest non-yanked release with
      # provenance. A yanked version never counts, even though its row keeps the
      # provenance observed before the yank. Plain SQL via the Sequel db handle
      # because ROM's DSL has no correlated-subquery update.
      def recompute_first_provenant_at(registry_id)
        packages.dataset.db.run(<<~SQL)
          UPDATE packages
          SET first_provenant_at = (
            SELECT MIN(pv.published_at) FROM package_versions pv
            WHERE pv.package_id = packages.id AND pv.provenance_kind IS NOT NULL
              AND pv.yanked = 0
          )
          WHERE registry_id = #{Integer(registry_id)}
        SQL
      end
    end
  end
end
