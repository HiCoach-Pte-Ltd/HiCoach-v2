# Something kept for a one-off group class, or for a weekly class as a whole (group_class_series):
# a place in line (GroupClassWait), or a student it is hidden from (GroupClassHiding).
module ForClassOrWeekly
  extend ActiveSupport::Concern

  included do
    belongs_to :group_class, optional: true
    belongs_to :group_class_series, optional: true
    belongs_to :learner

    validate { errors.add(:base, "is for a class or a weekly class") unless [ group_class_id, group_class_series_id ].one? }
  end

  class_methods do
    # The ones of a class: a week of a weekly class shares the weekly class's.
    def for_class(group_class) = where(key_for(group_class))

    # What a new one is made with for that class.
    def key_for(group_class)
      group_class.weekly? ? { group_class_series_id: group_class.group_class_series_id } : { group_class_id: group_class.id }
    end
  end
end
