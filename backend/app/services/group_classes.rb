# Classes several students join through one link (spec, "Group classes").
module GroupClasses
  # What a notification about a student's place says: which place, whose, and which class.
  def self.place_data(place)
    group_class = place.group_class
    { group_class_id: group_class.id, place_id: place.id, title: group_class.shown_title,
      starts_at: group_class.starts_at.in_time_zone.iso8601, learner_name: place.learner.name }
  end
end
