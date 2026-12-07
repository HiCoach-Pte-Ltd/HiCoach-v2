module Coach
  # The wording of the holiday screens (Holiday-review, Holiday-review-short-notice, Holiday-done), as
  # approved in the slice 2 plan: names in the row titles, no he / she.
  module HolidayLines
    SKIPPED_WEEK = "Skipped. Nothing is charged.".freeze
    POINT = "You get 1 penalty point.".freeze
    NO_POINT = "No penalty: more than 24 hours away.".freeze
    ALL_FAR = "No penalty: every lesson is more than 24 hours away.".freeze
    DATES_ONLY = "Gets your holiday dates.".freeze

    # What a lesson's cancellation does for its payer (a Lessons::Payment): credit alone goes back
    # (within 24 hours it reads as the lesson given back as credit); a card is never charged, its hold
    # is released or nothing was taken; credit with a card goes back too.
    def self.money(payment, within_24_hours:)
      payer = payment.payer_first_name
      card = payment.card_cents.positive?
      credit = payment.credit_minutes.positive?
      return credit_only(payment, within_24_hours) if credit && !card

      lines = [ "#{payer} isn't charged." ]
      lines << (payment.hold_placed? ? "The #{Copy.money(payment.card_cents)} hold on the card is released." : "Nothing is taken from the card.") if card
      lines << "#{Copy.credits(payment.credit_minutes)} goes back to #{payer}'s package." if credit
      lines.join(" ")
    end

    def self.credit_only(payment, within_24_hours)
      payer = payment.payer_first_name
      credits = Copy.credits(payment.credit_minutes)
      within_24_hours ? "#{payer} gets the lesson back as #{credits}." : "#{credits} goes back to #{payer}'s package."
    end
    private_class_method :credit_only

    # A holiday longer than one month says its length before the coach confirms, in case the dates were
    # a slip (spec, 7 Dec 2026; there is no maximum): "This holiday is 3 months long. Is that right?",
    # or, when it is not a whole number of months, "This holiday is more than 1 month long (41 days). Is
    # that right?". nil for a holiday of one month or less.
    def self.long_warning(starts_on, ends_on)
      day_after = ends_on + 1
      return if day_after <= starts_on.next_month

      months = (1..).find { starts_on.next_month(_1 + 1) > day_after }
      length = if starts_on.next_month(months) == day_after then "#{months} months long"
      else "more than #{months == 1 ? '1 month' : "#{months} months"} long (#{(day_after - starts_on).to_i} days)"
      end
      "This holiday is #{length}. Is that right?"
    end

    # "2 requests in these dates are declined: James Wu and Priya Lim."; nil for none.
    def self.requests(names)
      return if names.empty?

      count = names.size == 1 ? "1 request in these dates is" : "#{names.size} requests in these dates are"
      "#{count} declined: #{names.to_sentence}."
    end

    # "Thu 24 – Sun 27 Dec", "Thu 31 Dec – Sun 3 Jan"; one day: "Mon 14 Dec".
    def self.range(starts_on, ends_on)
      return Copy.day(starts_on) if starts_on == ends_on

      first = starts_on.month == ends_on.month && starts_on.year == ends_on.year ? starts_on.strftime("%a %-d") : Copy.day(starts_on)
      "#{first} – #{Copy.day(ends_on)}"
    end

    def self.blocked(starts_on, ends_on)
      "Your hours are blocked #{range(starts_on, ends_on)}, so no one can book them."
    end

    # A student's line under their name: when the series' lessons resume, when the one-off lessons'
    # learner next has a lesson, or just the dates. own: the payer is the learner.
    def self.student(kind:, date:, learner_name:, own:)
      case kind
      when :resume then own ? "Lessons resume #{Copy.day(date)}." : "#{Copy.first_name(learner_name)}'s lessons resume #{Copy.day(date)}."
      when :carry_on then "#{Copy.first_name(learner_name)}'s lessons carry on #{Copy.day(date)}."
      else DATES_ONLY
      end
    end

    # The Holiday-done card: title, lines (who lost which lesson, and what that means for the
    # payers), who was told, and when each learner's lessons resume.
    # lessons: [[learner_name, payer's name as the lines say it (Copy.line_names), starts_at,
    # Lessons::Payment]] cancelled, earliest first.
    # told: the payers' names. resumes: [[learner_name, date]].
    def self.done(lessons:, told:, resumes:)
      { title: lessons.empty? ? "No lessons cancelled" : "#{lessons.size == 1 ? '1 lesson' : "#{lessons.size} lessons"} cancelled",
        lines: lessons.empty? ? [] : [ "#{who(lessons)}. #{payers(lessons)}." ],
        told: (told.empty? ? nil : "#{told.to_sentence} #{told.size == 1 ? 'has' : 'have'} been told"),
        resume: (resumes.empty? ? nil : resumes.map { |name, date| "#{name} on #{Copy.day(date)}." }.join(" ")) }
    end

    # "Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec"
    def self.who(lessons)
      lessons.group_by(&:first).map { |name, group| "#{name} on #{group.map { Copy.day(_1[2]) }.to_sentence}" }.to_sentence
    end
    private_class_method :who

    # "Sarah isn't charged; Lisa's credit is back in the package"; payers who aren't charged share one
    # clause: "Sarah Koh and Sarah Chen aren't charged".
    def self.payers(lessons)
      by_payer = lessons.group_by { _1[1] }.transform_values { |group| group.map(&:last) }
      with_credit = by_payer.select { |_, payments| payments.any? { _1.credit_minutes.positive? } }.keys
      credit_only = with_credit.select { |payer| by_payer[payer].none? { _1.card_cents.positive? } }
      not_charged = by_payer.keys - credit_only
      [ ("#{not_charged.to_sentence} #{not_charged.size == 1 ? "isn't" : "aren't"} charged" if not_charged.any?),
        *with_credit.map { "#{_1}'s credit is back in the package" } ].compact.join("; ")
    end
    private_class_method :payers
  end
end
