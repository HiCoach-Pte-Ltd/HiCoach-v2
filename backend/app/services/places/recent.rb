module Places
  # The last places a coach used for lessons and classes, newest first: what the place box lists
  # before anything is typed, so a coach who teaches at the same courts never searches.
  # Each is {place_id, name, address}; name is the words the coach's latest lesson there shows.
  module Recent
    LIMIT = 5
    # How far back to look in each table: enough to find 5 different places.
    LOOK_BACK = 60

    def self.call(coach_profile)
      return [] unless coach_profile

      used = [ Lesson, RecurringSeries, GroupClass, GroupClassSeries ].flat_map do |model|
        model.where(coach_profile: coach_profile).where.not(place_id: nil).where.not(location_name: nil)
             .order(created_at: :desc).limit(LOOK_BACK).pluck(:place_id, :location_name, :created_at)
      end
      latest = used.sort_by { -_1[2].to_f }.uniq(&:first).first(LIMIT)
      addresses = Place.where(id: latest.map(&:first)).pluck(:id, :address).to_h
      latest.map { |id, name, _at| { place_id: id, name: name, address: addresses[id] } }
    end
  end
end
