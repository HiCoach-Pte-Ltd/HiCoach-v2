module Coach
  # The Students tab (docs/superpowers/specs/2026-12-09-students-tab-design.md): one row for each
  # learner the coach has, with the lessons taught (a group class counts as one, StudentClasses), what the coach earned from them after HiCoach's
  # fee, the last lesson, the next one, and the credit left to book with. Every figure is worked out here; the app
  # only shows it.
  class StudentsOverview
    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    def call
      pairs = read(@coach.coach_students)
      rows = pairs.map { |learner_id, learner_pairs| row(learner_id, learner_pairs) }
      { count_line: rows.one? ? "1 student" : "#{rows.size} students",
        invited_line: invited_line, packages_on_offer: @coach.packages.where(status: "active").exists?,
        students: rows.sort_by { order(_1) }.map { _1.except(:joined_on) } }
    end

    # One student's row, as call lists it (the student's page shows the same card); nil when the
    # learner is not the coach's student.
    def row_for(learner_id)
      pairs = read(@coach.coach_students.where(learner_id: learner_id))
      return nil if pairs.empty?

      row(pairs.keys.first, pairs.values.first).except(:joined_on)
    end

    private

    NAMES_SHOWN = 3
    private_constant :NAMES_SHOWN

    # "Mr Ong, Aaron Lee, Mrs Goh and 2 more", under "Invited, not joined yet" in the app: those the coach sent their booking page
    # (InviteList). An invitation goes when that person joins. nil for none.
    def invited_line
      names = @coach.invited_students.current(@now).where.not(sent_at: nil).order(:created_at, :id).pluck(:name)
      return if names.empty?

      names = [ *names.first(NAMES_SHOWN), "#{names.size - NAMES_SHOWN} more" ] if names.size > NAMES_SHOWN
      names.to_sentence(last_word_connector: " and ")
    end

    # The coach's students in scope, by learner, with everything their rows need read once.
    def read(coach_students)
      pairs = coach_students.includes(:payer, learner: :user).to_a
      @acting = Children.acting(pairs).to_set(&:id)
      pairs = pairs.group_by(&:learner_id)
      @earned = StudentEarnings.new(@coach).by_learner
      @taught = taught_by_learner(pairs.keys)
      @latest_payer = latest_payer_by_learner(pairs.keys)
      @next = next_by_learner(pairs.keys)
      @credit = open_batches(pairs.values.flatten.map(&:payer_id).uniq)
      @sports = Sport.where(id: CreditBatch.where(coach_profile_id: @coach.id).distinct.select(:sport_id)).pluck(:id, :name).to_h
      pairs
    end

    def row(learner_id, learner_pairs)
      learner = learner_pairs.first.learner
      payers = learner_pairs.map(&:payer).uniq.sort_by(&:name)
      # With two parents and one gone, the card is for the one who is still here.
      still_here = learner_pairs.reject { Identity::Access.student_shut?(_1) }.presence
      # And with one removed as the child's parent, for one who can still book for the child.
      candidates = (still_here || learner_pairs).select { @acting.include?(_1.id) }.presence || still_here || learner_pairs
      payer = candidates.map(&:payer).find { _1.id == @latest_payer[learner_id] } || candidates.max_by(&:joined_on).payer
      taught = @taught[learner_id]
      count = taught&.first.to_i
      earned = @earned.fetch(learner_id, 0)
      { learner_id: learner_id, payer_id: payer.id, name: learner.name, learner_age: Copy.learner_age(learner, @now),
        payer_line: payer_line(learner, still_here ? payers & still_here.map(&:payer) : payers), payer_first_name: Copy.first_name(payer.name),
        lessons_taught: count, earned_cents: earned, earned: (Copy.money(earned) if earned.positive?),
        last_lesson_on: taught&.last&.in_time_zone&.to_date&.iso8601, last_lesson: (day(taught.last) if count.positive?),
        next_lesson: @next[learner_id]&.then { Copy.day_time(_1.in_time_zone) },
        credit: payers.flat_map { credit_lines(_1) },
        shut_line: (shut_line(learner_pairs.first) unless still_here),
        joined_on: learner_pairs.map(&:joined_on).max }
    end

    # "Lisa Moh pays", or with two parents "Lisa Moh and Tom Moh pay"; nil for a student who pays.
    def payer_line(learner, payers)
      return nil if payers.all? { _1.id == learner.user_id }
      payers.one? ? "#{payers.first.name} pays" : "#{payers.map(&:name).to_sentence} pay"
    end

    # Why nothing new can be sent to them (Identity::Access.check_student! refuses it), in place of the
    # card's New lesson and Package.
    def shut_line(pair)
      person = [ pair.payer, pair.learner.user ].compact.find { Identity::Access.refused?(_1) }
      name = Copy.first_name(person.name)
      Copy.sentences(Identity::Access.closed?(person) ? "#{name} is no longer on HiCoach." : "#{name}'s account is switched off.")
    end

    # { learner id => [completed lessons and classes, latest start of them] }
    def taught_by_learner(learner_ids)
      lessons = Lesson.where(coach_profile: @coach, learner_id: learner_ids, status: "completed")
                      .group(:learner_id).pluck(:learner_id, Arel.sql("COUNT(*)"), Arel.sql("MAX(starts_at)"))
      classes = StudentClasses.taught(@coach, learner_ids, @now)
                              .group(:learner_id).pluck(:learner_id, Arel.sql("COUNT(*)"), Arel.sql("MAX(group_classes.starts_at)"))
      (lessons + classes).group_by(&:first).transform_values { |rows| [ rows.sum { _1[1] }, rows.map(&:last).max ] }
    end

    # { learner id => the payer of their latest lesson with the coach, whatever became of it }
    def latest_payer_by_learner(learner_ids)
      Lesson.where(coach_profile: @coach, learner_id: learner_ids).where.not(payer_id: nil)
            .order(:starts_at, :created_at).pluck(:learner_id, :payer_id).to_h
    end

    # { learner id => the start of their earliest lesson still to come, waiting or confirmed, or group class }
    def next_by_learner(learner_ids)
      lessons = Lesson.where(coach_profile: @coach, learner_id: learner_ids, status: Lesson::OPEN_STATUSES)
                      .where("starts_at > ?", @now).group(:learner_id).minimum(:starts_at)
      classes = StudentClasses.ahead(@coach, learner_ids, @now).where("group_classes.starts_at > ?", @now)
                              .group(:learner_id).minimum("group_classes.starts_at")
      lessons.merge(classes) { |_id, lesson, group_class| [ lesson, group_class ].min }
    end

    # { [payer id, sport id] => their batches with something left, as Credits.open_batches }, read once.
    def open_batches(payer_ids)
      CreditBatch.where(coach_profile_id: @coach.id, payer_id: payer_ids).bookable(Credits.today(@now)).includes(:credit_uses)
                 .select { _1.left_minutes.positive? }.group_by { [ _1.payer_id, _1.sport_id ] }
    end

    # One line for each sport the payer has credit left in with the coach.
    def credit_lines(payer)
      @sports.filter_map do |sport_id, sport_name|
        batches = @credit.fetch([ payer.id, sport_id ], [])
        line = Credits.line(Credits.balance_of(batches), sport_name: sport_name, now: @now, owner: Copy.first_name(payer.name))
        { line: line, package_used: package_used(batches.first) } if line
      end
    end

    # How much of the package behind the soonest-expiring credit (batch) is booked or used; nil when
    # that credit didn't come from a package.
    def package_used(batch)
      return nil unless batch.from_package? && batch.minutes.positive?
      (batch.taken_minutes.to_f / batch.minutes).round(2)
    end

    # "Tue 8 Dec", with the year when it isn't this year's: "Tue 8 Dec 2025".
    def day(time)
      date = time.in_time_zone.to_date
      date.year == @now.year ? Copy.day(date) : "#{Copy.day(date)} #{date.year}"
    end

    # Nothing taught yet first, the latest joined first; then the latest lesson first; then by name.
    def order(row)
      if row[:lessons_taught].zero?
        [ 0, -row[:joined_on].jd, row[:name] ]
      else
        [ 1, -Date.iso8601(row[:last_lesson_on]).jd, row[:name] ]
      end
    end
  end
end
