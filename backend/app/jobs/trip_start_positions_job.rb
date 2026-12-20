# Every day: reads again, through Places.refresh, where the trips of each coach in Find a coach start once
# Google's 30 days for keeping the position have run out (ClearPlacePositionsJob clears it), so a listed
# coach keeps a distance and none is kept longer than Google allows. Until it runs, the coach counts as
# having no position. One look-up a coach a month (plan of 14 Dec 2026, "Costs"). Only listed coaches: a
# coach who isn't in Find a coach needs no distance. The same for the places of their classes to come that
# anyone can find, which Find a coach's "Group classes" measures (Explore::Classes): one more look-up a place
# a month.
class TripStartPositionsJob < ApplicationJob
  queue_as :default

  def perform
    return unless Places.on?

    now = Time.current
    # Uncached: the job reads who is switched off and who has points now, not what it read an hour ago.
    ActiveRecord::Base.uncached do
      # The one that has waited longest first (never read: first of all), so a run Google cuts short has read
      # those; the id only settles a tie.
      coaches = Explore::Listed.coaches(now: now)
      places = (coaches.filter_map(&:trips_start_place) + class_places(coaches, now)).uniq
      places.sort_by { [ _1.position_fetched_at || Time.at(0), _1.id ] }.each do |place|
        next if place.position?(now)

        Places.refresh(place, now: now)
      rescue Places::NotFound
        next # Google no longer knows the place; the coach stays without a distance until they pick another
      rescue Places::Unavailable
        break # Google can't be reached; tomorrow's run reads the rest
      end
    end
  end

  private

  def class_places(coaches, now)
    to_come = GroupClass.where(coach_profile_id: coaches.map(&:id), status: "open").where("starts_at > ?", now)
    listed = to_come.where(listed: true).or(to_come.where(group_class_series_id: GroupClassSeries.where(listed: true).select(:id)))
    Place.where(id: listed.select(:place_id)).to_a
  end
end
