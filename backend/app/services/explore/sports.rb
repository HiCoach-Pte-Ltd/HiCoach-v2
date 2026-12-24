module Explore
  # The sports in Find a coach's search box (spec, "Find a coach, 14 Dec 2026", 7): those that at least one
  # listed coach has a rate for, the one with most coaches first (then by name).
  module Sports
    Entry = Data.define(:key, :name, :coaches)

    # The word for a sport in the address: "tennis".
    def self.key(sport) = sport.name.parameterize

    # coaches: Listed.coaches, for a screen that has read them (as Search and Classes take them).
    def self.call(now: Time.current, coaches: Listed.coaches(now: now))
      coaches.flat_map { |coach| Requests::Book.coach_sports(coach).map(&:sport) }
            .tally.map { |sport, count| Entry.new(key: key(sport), name: sport.name, coaches: count) }
            .sort_by { [ -_1.coaches, _1.name ] }
    end
  end
end
