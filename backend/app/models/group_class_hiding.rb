# A student a group class is hidden from (spec, "Hiding a class from a student", Joshua, 11 Dec 2026):
# a one-off class, or a weekly class as a whole. GroupClasses::Hiding says who then can't see it.
class GroupClassHiding < ApplicationRecord
  include ForClassOrWeekly

  validates :learner_id, uniqueness: { scope: %i[group_class_id group_class_series_id] }
end
