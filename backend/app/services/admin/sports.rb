module Admin
  # HiCoach's list of sports from the admin panel (spec, "Coach set-up, 7 Dec 2026": rename or merge
  # sports, and move a coach's listing from one sport to another, for example "Paddle" to "Padel").
  # A sport's lessons, series, classes and price changes go with it, so nothing is left on a sport
  # that has gone.
  class Sports
    # Every table that names a sport; each also names the coach.
    TABLES = [ CoachSport, Lesson, RecurringSeries, GroupClass, GroupClassSeries, PriceChange ].freeze

    def rename!(sport, name)
      name = name.to_s.squish
      unless Coach::Sports::NAME_LENGTH.cover?(name.length) && Coach::Sports::NAME_FORMAT.match?(name)
        raise Refused, "Type the sport's name, 2 to 40 letters."
      end

      other = Sport.where.not(id: sport.id).find_by("lower(name) = ?", name.downcase)
      raise Refused, "#{other.name} is already a sport. Merge #{sport.name} into it instead." if other

      sport.update!(name: name)
      sport
    end

    # Everything on `from` moves to `into`, then `from` goes. A coach who teaches both has a rate for
    # each, so the merge waits until staff move or remove one of them (named in the refusal).
    def merge!(from, into)
      raise Refused, "Pick a different sport to merge into." if from.id == into.id

      both = CoachProfile.joins(:coach_sports).where(coach_sports: { sport_id: from.id })
                         .where(id: CoachSport.where(sport_id: into.id).select(:coach_profile_id)).includes(:user)
      if both.any?
        raise Refused, "#{both.map { _1.user.name }.to_sentence} #{both.size == 1 ? 'teaches' : 'teach'} both #{from.name} and " \
                       "#{into.name}, with a rate for each. Move or remove one of their listings first."
      end

      Sport.transaction do
        TABLES.each { _1.where(sport_id: from.id).update_all(sport_id: into.id) }
        from.reload.destroy!
      end
      into
    end

    # One coach's listing, with their lessons, series, classes and price changes for it, moves from
    # `from` to `to`.
    def move!(coach_profile, from, to)
      raise Refused, "Pick a different sport to move to." if from.id == to.id

      CoachLock.with(coach_profile) do
        listing = coach_profile.coach_sports.find_by(sport: from) || raise(Refused, "#{coach_profile.user.name} doesn't teach #{from.name}.")
        if coach_profile.coach_sports.exists?(sport: to)
          raise Refused, "#{coach_profile.user.name} already teaches #{to.name}. Remove one of the two listings in the coach app first."
        end

        listing.update!(sport: to)
        (TABLES - [ CoachSport ]).each { _1.where(coach_profile_id: coach_profile.id, sport_id: from.id).update_all(sport_id: to.id) }
      end
      to
    end
  end
end
