# Staff have checked the ID of every coach in the fixtures, so no payout waits for it (Payouts::IdFirst).
# test/services/payouts/id_first_test.rb is about those that do.
module IdsChecked
  extend ActiveSupport::Concern
  included { setup { CoachProfile.update_all(id_checked_at: t("2026-11-01 09:00")) } }
end
