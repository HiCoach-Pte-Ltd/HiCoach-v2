module Coach
  # The coach's review before setting a holiday for one student (spec, "A coach's holiday for one
  # student", Joshua, 9 Dec 2026): what it cancels with this coach (StudentHolidays::Plan with
  # coach:), in the coach's words, the "Waive the late charges" switch when a lesson or a class
  # place would be charged, and who is told. Every sentence is written here; the app shows it as given.
  class StudentHolidayReview < ::Student::HolidayReview
    WAIVE_LABEL = "Waive the late charges".freeze

    def initialize(plan, now:)
      super(plan, plan.user, now: now)
    end

    def learner = @plan.learners.first

    # "Chloe's holiday, Sat 19 Dec – Sat 9 Jan"
    def title = Copy.sentences("#{Copy.first_name(learner.name)}'s holiday, #{::Student::HolidaysPage.dates(@plan.starts_on, @plan.ends_on)}")

    def intro
      Copy.sentences("#{Copy.first_name(learner.name)}'s lessons with you in these dates are cancelled, and no weekly lessons are made in them. " \
        "Lessons with other coaches don't change.")
    end

    def nothing_line
      "Nothing is booked with you in those dates. No weekly lessons will be made in them." if @plan.empty?
    end

    # The switch, when a lesson or a class place would be charged; nil otherwise.
    def waive = StudentHolidayReview.waive([ self ])

    # "Lisa and Tom are told."
    def told_line = StudentHolidayReview.told_line(StudentHolidays::Set.told_by_coach(@plan))

    def as_json(*)
      { learner_id: learner.id, learner_name: learner.name, starts_on: starts_on, ends_on: ends_on, title: title, intro: intro,
        warning: warning, lines: lines.map(&:to_h), nothing_line: nothing_line, resume_lines: resume_lines, waive: waive,
        told_line: told_line, button: button, shown: shown }
    end

    def charged_payers = @plan.items.select { _1.lesson && _1.decision.charged }.map(&:payer)
    def charged_places = @plan.places.select { GroupClasses::LateCancel.late?(_1, now: @now) }

    # For one or more reviews (a change can add days on both sides): what turning it on does. A lesson
    # comes back as credit; a class gives no credit, so its place is free.
    def self.waive(reviews)
      payers = reviews.flat_map(&:charged_payers).uniq
      places = reviews.flat_map(&:charged_places)
      return if payers.empty? && places.empty?

      { label: WAIVE_LABEL, detail: Copy.sentences([ (lessons_waived(payers) if payers.any?), (places_waived(places) if places.any?) ].compact.join(" ")) }
    end

    def self.lessons_waived(payers)
      "#{payers.map { Copy.first_name(_1.name) }.to_sentence} #{payers.one? ? 'is' : 'are'} still charged and " \
        "#{payers.one? ? 'gets' : 'get'} each lesson back as credit with you."
    end

    # "Lisa pays nothing for the class place."
    def self.places_waived(places)
      payers = places.map(&:payer).uniq
      "#{payers.map { Copy.first_name(_1.name) }.to_sentence} #{payers.one? ? 'pays' : 'pay'} nothing for the class " \
        "#{'place'.pluralize(places.size)}, so you aren't paid for #{places.one? ? 'it' : 'them'}."
    end
    private_class_method :lessons_waived, :places_waived

    def self.told_line(people)
      names = told_names(people)
      Copy.sentences("#{names.to_sentence} #{names.one? ? 'is' : 'are'} told.") if names.any?
    end

    # Without anyone whose account is shut: they can't read it, and the coach isn't told why.
    def self.told_names(people) = people.reject { Identity::Access.refused?(_1) }.map { Copy.first_name(_1.name) }.uniq

    private

    # "Sat 19 Dec, 11:00 am": the student and the coach go without saying.
    def title_for(starts_at, _coach, _learner) = Copy.day_time(starts_at)
    def with_coach(_coach) = ""

    def cost(item)
      payment = Lessons::Payment.new(item.lesson, now: @now)
      unless item.decision.charged
        return "#{Copy.old_app_money_back_to(payment.payer_first_name)} #{Copy::OLD_APP_STAYS_CANCELLED}" if item.lesson.paid_in_old_app

        back = Credits.back_clauses(payment.back_minutes, payment.expired_minutes, payment.payer_first_name)
        taken = Payments::TakenEarly.back_clause(item.lesson, now: @now)
        return [ (taken ? "#{taken.upcase_first} for #{payment.payer_first_name}." : "Nothing is charged."), *back.map { "#{_1.upcase_first}." } ].join(" ")
      end

      "It's inside your cancellation window, so #{Cancellations::OutcomeLines.new(item.lesson, item.decision, payment).charge_clause}."
    end
  end
end
