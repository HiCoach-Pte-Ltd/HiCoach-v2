# One thing a staff member did in the admin panel that no other record keeps: who may approve payouts, a photo or video
# removed for good, the sports list, a banner taken down, and a moved student who is 18 after all. words: as the Staff page says it. coach_profile: whose page
# it was done on, if it was one coach's. Never changed; deleted after 1 year
# (Retention, docs/data-retention.md: "Security log").
class StaffAction < ApplicationRecord
  belongs_to :staff, class_name: "User"
  belongs_to :coach_profile, optional: true

  validates :words, presence: true
end
