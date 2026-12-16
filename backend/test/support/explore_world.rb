# Coaches for the Find a coach tests. The fixture coaches have no sport or rate, so none of them is listed;
# a test makes the ones it needs.
module ExploreWorld
  FAR_PLACES = {
    # Kallang Tennis Centre, Farrer Park Tennis Centre: positions from Places::Fake.
    kallang: "ChIJkallang01", farrer: "ChIJfarrer02"
  }.freeze

  # A coach a student could book: one sport (or several, name => cents) and weekly hours. `place` is a key of
  # FAR_PLACES whose position is read now (nil: no trip start). Returns the CoachProfile.
  def make_coach(name, rates: { "Tennis" => 8000 }, tags: [], verified: false, place: nil, hours: true, fetched_at: Time.current)
    user = User.create!(name: name, email: "#{name.parameterize}@example.sg", roles: %w[coach])
    coach = CoachProfile.create!(user: user, tags: tags, verified_at: (Time.current if verified))
    rates.each do |sport_name, cents|
      sport = Sport.find_by("lower(name) = ?", sport_name.downcase) || Sport.create!(name: sport_name)
      CoachSport.create!(coach_profile: coach, sport: sport, hourly_rate_cents: cents)
    end
    WeeklyAvailability.create!(coach_profile: coach, weekday: 1, start_minute: 17 * 60, end_minute: 21 * 60) if hours
    put_trips_at(coach, place, fetched_at) if place
    coach
  end

  def put_trips_at(coach, place, fetched_at = Time.current)
    id = FAR_PLACES.fetch(place)
    name, address, latitude, longitude = Places::Fake::PLACES.fetch(id)
    record = Place.create_with(address: "#{name}, #{address}").find_or_create_by!(google_place_id: id)
    record.update!(latitude: latitude, longitude: longitude, position_fetched_at: fetched_at)
    coach.update!(trips_start_place: record)
  end

  # Gives the coach `count` penalty points, the last one now.
  def give_points(coach, count, now: Time.current)
    count.times do |n|
      coach.penalty_points.create!(reason: "added_by_staff", added_by: users(:daniel), note: "Test", given_at: now - n.hours)
    end
  end
end
