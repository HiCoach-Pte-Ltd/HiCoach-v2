module Admin
  # What staff need to choose between two listings of one coach, side by side (Joshua, 9 Dec 2026: a
  # coach who teaches both sports of a merge has a rate for each; staff keep one, and the page makes
  # the two easy to compare). For each listing: its rate, when it was added, and how much hangs on
  # it: lessons to come and done, students, weekly lessons, classes to come, and a price rise that
  # is waiting.
  class ListingComparison
    Side = Struct.new(:sport, :listing, :rate_cents, :added_at, :lessons_to_come, :next_lesson_at, :lessons_done,
                      :last_lesson_at, :students, :weekly_lessons, :classes_to_come, :waiting_rise, keyword_init: true)

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now
    end

    # The coaches who teach both sports, by name.
    def self.coaches_teaching_both(sport_a, sport_b)
      CoachProfile.where(id: CoachSport.where(sport_id: sport_a.id).select(:coach_profile_id))
                  .where(id: CoachSport.where(sport_id: sport_b.id).select(:coach_profile_id))
                  .includes(:user).sort_by { _1.user.name.downcase }
    end

    # [side for sport_a, side for sport_b], or nil unless the coach teaches both.
    def call(sport_a, sport_b)
      sides = [ sport_a, sport_b ].map { side(_1) }
      sides if sides.all?
    end

    # One listing, or nil when the coach doesn't teach that sport.
    def side(sport)
      listing = @coach.coach_sports.find_by(sport: sport)
      return unless listing

      lessons = Lesson.where(coach_profile: @coach, sport: sport)
      to_come = lessons.where(status: Lesson::OPEN_STATUSES).where("ends_at > ?", @now)
      done = lessons.where(status: "completed")
      rise = PriceChange.where(coach_profile: @coach, sport: sport, cancelled_at: nil).where("rises_from > ?", @now).order(:rises_from).first
      Side.new(
        sport: sport, listing: listing, rate_cents: listing.hourly_rate_cents, added_at: listing.created_at,
        lessons_to_come: to_come.count, next_lesson_at: to_come.minimum(:starts_at),
        lessons_done: done.count, last_lesson_at: done.maximum(:starts_at),
        students: lessons.where.not(status: %w[cancelled declined class_made]).distinct.count(:learner_id),
        weekly_lessons: RecurringSeries.where(coach_profile: @coach, sport: sport, status: %w[waiting_for_coach waiting_for_student active]).count,
        classes_to_come: GroupClass.where(coach_profile: @coach, sport: sport, status: "open").where("starts_at > ?", @now).count,
        waiting_rise: rise
      )
    end
  end
end
