# When HiCoach staff checked a coach's ID (spec, "Decisions of 21 Dec 2026", "The badge"). verified_at is the
# day both the ID and a coaching certificate had been checked. A coach verified under the old rule, or in the
# old app, has verified_at and no day here.
class AddIdCheckedAtToCoachProfiles < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_profiles, :id_checked_at, :datetime
  end
end
