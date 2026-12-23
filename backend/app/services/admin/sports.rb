module Admin
  # HiCoach's list of sports from the admin panel (spec, "Coach set-up, 7 Dec 2026": rename or merge
  # sports, and move a coach's listing from one sport to another, for example "Paddle" to "Padel").
  # A sport's lessons, series, classes and price changes go with it, so nothing is left on a sport
  # that has gone.
  class Sports
    # Every table that names a sport; each also names the coach.
    TABLES = [ CoachSport, Lesson, RecurringSeries, GroupClass, GroupClassSeries, PriceChange, Package, PackagePurchase, CreditBatch ].freeze

    def rename!(sport, name)
      name = name.to_s.squish
      unless Coach::Sports::NAME_LENGTH.cover?(name.length) && Coach::Sports::NAME_FORMAT.match?(name)
        raise Refused.new("Type the sport's name, 2 to 40 letters.", field: :name)
      end

      other = Sport.where.not(id: sport.id).find_by("lower(name) = ?", name.downcase)
      raise Refused.new("#{other.name} is already a sport. Merge #{sport.name} into it instead.", field: :name) if other

      sport.update!(name: name)
      sport
    end

    # Raised when a coach teaches both sports: staff choose which of that coach's listings to keep on
    # the compare page (sports are [from, into]).
    class TeachBoth < Refused
      attr_reader :sports

      def initialize(message, sports)
        super(message)
        @sports = sports
      end
    end

    # Everything on `from` moves to `into`, then `from` goes. A coach who teaches both has a rate for
    # each, so the merge waits until staff have kept one of that coach's two listings (keep_one!).
    def merge!(from, into)
      raise Refused.new("Pick a different sport to merge into.", field: :into_id) if from.id == into.id

      both = ListingComparison.coaches_teaching_both(from, into)
      if both.any?
        raise TeachBoth.new("#{both.map { _1.user.name }.to_sentence} #{both.size == 1 ? 'teaches' : 'teach'} both #{from.name} and " \
                            "#{into.name}, with a rate for each. Choose which listing each keeps, then merge.", [ from, into ])
      end

      Sport.transaction do
        TABLES.each { _1.where(sport_id: from.id).update_all(sport_id: into.id) }
        # A HiCoach promo code limited to the sport is limited to the one it became.
        PromoCode.where("? = ANY(only_sport_ids)", from.id)
                 .update_all([ "only_sport_ids = array_replace(only_sport_ids, ?::uuid, ?::uuid)", from.id, into.id ])
        from.reload.destroy!
      end
      into
    end

    # A coach who teaches both keeps one listing: the other is removed, and the lessons, weekly
    # lessons, classes and price changes on it move to the kept sport. The kept listing's rate is the
    # coach's rate from now on; lessons and weekly lessons already booked keep the price they were
    # booked at (each carries its own).
    def keep_one!(coach_profile, keep:, drop:)
      raise Refused, "Pick two different sports." if keep.id == drop.id

      CoachLock.with(coach_profile) do
        dropped = coach_profile.coach_sports.find_by(sport: drop)
        unless dropped && coach_profile.coach_sports.exists?(sport: keep)
          raise Refused, "#{coach_profile.user.name} no longer teaches both #{keep.name} and #{drop.name}."
        end

        (TABLES - [ CoachSport ]).each { _1.where(coach_profile_id: coach_profile.id, sport_id: drop.id).update_all(sport_id: keep.id) }
        dropped.destroy!
      end
      keep
    end

    # One coach's listing, with their lessons, series, classes and price changes for it, moves from
    # `from` to `to`.
    def move!(coach_profile, from, to)
      raise Refused.new("Pick a different sport to move to.", field: :to_sport_id) if from.id == to.id

      CoachLock.with(coach_profile) do
        listing = coach_profile.coach_sports.find_by(sport: from) || raise(Refused, "#{coach_profile.user.name} doesn't teach #{from.name}.")
        if coach_profile.coach_sports.exists?(sport: to)
          raise TeachBoth.new("#{coach_profile.user.name} already teaches #{to.name}. Choose which of the two listings to keep.", [ from, to ])
        end

        listing.update!(sport: to)
        (TABLES - [ CoachSport ]).each { _1.where(coach_profile_id: coach_profile.id, sport_id: from.id).update_all(sport_id: to.id) }
      end
      to
    end
  end
end
