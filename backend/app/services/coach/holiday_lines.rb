module Coach
  # The wording of the holiday screens (Holiday-review, Holiday-review-short-notice, Holiday-done), as
  # approved in the slice 2 plan: names in the row titles, no he / she.
  module HolidayLines
    SKIPPED_WEEK = "Skipped. Nothing is charged.".freeze
    POINT = "You get 1 penalty point.".freeze
    NO_POINT = "No penalty: more than 24 hours away.".freeze
    ALL_FAR = "No penalty: every lesson is more than 24 hours away.".freeze
    DATES_ONLY = "Gets your holiday dates.".freeze
    # Removing a holiday or changing its dates (wording Recommended, 7 Dec 2026).
    PAST_DAYS_STAY = "The days already past stay as holiday.".freeze
    NOTICE_STAYS = "Lessons less than 24 hours away stay cancelled, so no student is put back in a lesson without warning.".freeze
    OLD_APP_STAYS = "A lesson that was paid for in the old app stays cancelled: HiCoach gives that money back.".freeze
    POINTS_STAY = "Penalty points and declined requests from this holiday stay as they are.".freeze

    # What a lesson's cancellation does for its payer (a Lessons::Payment): credit alone goes back
    # (within 24 hours it reads as the lesson given back as credit); a card is never charged, its hold
    # is released or nothing was taken; credit with a card goes back too. Credit past its last day doesn't.
    def self.money(payment, within_24_hours:)
      payer = payment.payer_first_name
      return Copy.sentences("#{Copy.old_app_money_back_to(payer)} #{Copy::OLD_APP_STAYS_CANCELLED}") if payment.lesson.paid_in_old_app

      card = payment.card_cents.positive?
      return credit_only(payment, within_24_hours) if payment.back_minutes.positive? && payment.expired_minutes.zero? && !card

      lines = [ "#{payer} isn't charged." ]
      if (taken = Payments::TakenEarly.back_clause(payment.lesson, now: Time.current)) then lines = [ "#{taken.upcase_first} for #{payer}." ]
      elsif card
        lines << (payment.hold_placed? ? "The #{Copy.money(payment.held_cents)} hold on the card is released." : "Nothing is taken from the card.")
      end
      lines += Credits.back_clauses(payment.back_minutes, payment.expired_minutes, payer, kept_until: Credits.kept_until(Time.current)).map { "#{_1.upcase_first}." }
      Copy.sentences(lines.join(" "))
    end

    def self.credit_only(payment, within_24_hours)
      payer = payment.payer_first_name
      credits = Copy.credits(payment.credit_minutes)
      Copy.sentences(within_24_hours ? "#{payer} gets the lesson back as #{credits}." : "#{credits} goes back to #{payer}'s credits.")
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

    # What the holiday does to a group class in its dates, by how many students are in it. point:
    # it is less than 24 hours away, so the coach gets a penalty point, as for a lesson.
    def self.group_class(joined, point: false)
      return "Cancelled. Nobody has joined yet." if joined.zero?

      "Cancelled. #{joined == 1 ? 'Its student is' : "Its #{joined} students are"} told, and nobody is charged.#{" #{POINT}" if point}"
    end

    # "Saturday drills has no class on Sat 1 May. Its students are told 4 weeks before."
    def self.later_classes(title, days)
      on = days.one? ? "on #{Copy.day(days.first)}" : "from #{Copy.day(days.first)} to #{Copy.day(days.last)}"
      "#{title} has no class #{on}. Its students are told 4 weeks before."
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

    def self.open_again(starts_on, ends_on)
      "Your hours #{range(starts_on, ends_on)} are open again, so students can book them."
    end

    # "2 lessons are back on: Sarah Chen, Thu 24 Dec and Chloe, Sat 26 Dec."; nil for none.
    # lessons: [[learner_name, starts_at]], earliest first.
    def self.back(lessons)
      return if lessons.empty?

      "#{lessons.size == 1 ? '1 lesson is' : "#{lessons.size} lessons are"} back on: #{named_days(lessons)}."
    end

    # "1 lesson stays cancelled: Marcus, Sat 19 Dec." (spec, 7 Dec 2026); nil for none.
    def self.staying(lessons)
      return if lessons.empty?

      "#{lessons.size == 1 ? '1 lesson stays' : "#{lessons.size} lessons stay"} cancelled: #{named_days(lessons)}."
    end

    # "2 classes stay cancelled: Weekly rally on Wed 23 Dec and Wed 30 Dec. To run them, make them again."; nil for none.
    # classes: [[title, starts_at]], earliest first.
    def self.classes_staying(classes)
      return if classes.empty?

      named = classes.group_by(&:first).map { |title, group| "#{title} on #{group.map { Copy.day(_1[1]) }.uniq.to_sentence}" }.to_sentence
      return "1 class stays cancelled: #{named}. To run it, make it again." if classes.one?

      "#{classes.size} classes stay cancelled: #{named}. To run them, make them again."
    end

    # A told student's line on the review: "Back on Thu 24 Dec.", "Cancelled Thu 31 Dec.", or both.
    def self.changed(back:, cancelled:)
      [ ("Back on #{back.map { Copy.day(_1) }.uniq.to_sentence}." if back.any?),
        ("Cancelled #{cancelled.map { Copy.day(_1) }.uniq.to_sentence}." if cancelled.any?) ].compact.join(" ")
    end

    # "Marcus, Sat 19 Dec and Sat 26 Dec and Chloe, Sun 20 Dec": first names, unless two learners share one.
    def self.named_days(lessons)
      names = Copy.line_names(lessons.map(&:first))
      lessons.group_by(&:first).map { |name, group| "#{names[name]}, #{group.map { Copy.day(_1[1]) }.uniq.to_sentence}" }.to_sentence
    end
    private_class_method :named_days

    # A student's line under their name: when the series' lessons resume, when the one-off lessons'
    # learner next has a lesson, or just the dates. own: the payer is the learner.
    def self.student(kind:, date:, learner_name:, own:)
      line = case kind
      when :resume then own ? "Lessons resume #{Copy.day(date)}." : "#{Copy.first_name(learner_name)}'s lessons resume #{Copy.day(date)}."
      when :carry_on then "#{Copy.first_name(learner_name)}'s lessons carry on #{Copy.day(date)}."
      else DATES_ONLY
      end
      Copy.sentences(line)
    end

    # The Holiday-done card: title, lines (who lost which lesson, and what that means for the
    # payers), who was told, and when each learner's lessons resume.
    # lessons: [[learner_name, payer's name as the lines say it (Copy.line_names), starts_at,
    # Lessons::Payment]] cancelled, earliest first.
    # told: the payers' names. resumes: [[learner_name, date]].
    # classes: the group classes cancelled, [[title, starts_at, how many students were in it]]; they
    # add to the title ("2 lessons and 1 class cancelled") and get a line of their own.
    # long: the same of a holiday that touches many, for a page that opens one row at a time (long_list); each of its
    # parts, and long itself, is nil when there are few enough to read as a sentence.
    def self.done(lessons:, told:, resumes:, classes: [])
      counts = [ ("#{lessons.size == 1 ? '1 lesson' : "#{lessons.size} lessons"}" if lessons.any?),
                 ("#{classes.size == 1 ? '1 class' : "#{classes.size} classes"}" if classes.any?) ].compact
      { title: counts.empty? ? "No lessons cancelled" : "#{counts.to_sentence} cancelled",
        lines: [ ("#{who(lessons)}. #{payers(lessons)}." if lessons.any?), classes_done(classes) ].compact,
        told: (told.empty? ? nil : "#{told.to_sentence} #{told.size == 1 ? 'has' : 'have'} been told"),
        resume: (resumes.empty? ? nil : resumes.map { |name, date| "#{name} on #{Copy.day(date)}." }.join(" ")),
        long: { lessons: long_lessons(lessons, classes), told: long_told(told),
                resume: long_list(resumes.map { |name, date| "#{name} on #{Copy.day(date)}" }) { "#{_1}." } }.compact.presence }
    end

    # Names past this many are told as the first NAMED "and 15 more".
    MANY = 6
    NAMED = 5

    # { short: "Sarah Chen, Chloe, Marcus Tan, Priya Lim, Alex Tan and 15 more have been told", all: every name }; nil for few.
    def self.long_told(names) = long_list(names) { "#{_1} have been told" }

    # The block makes a sentence of "Sarah Chen, Chloe, Marcus Tan, Priya Lim, Alex Tan and 15 more".
    def self.long_list(items)
      return if items.size <= MANY

      { short: yield("#{items.first(NAMED).join(', ')} and #{items.size - NAMED} more"), all: items }
    end
    private_class_method :long_list

    # Who lost which lesson, one to a line, then whose credit is back. A holiday charges nobody.
    def self.long_lessons(lessons, classes)
      long = long_list(lessons.map(&:first).uniq) { "#{_1}. Nobody is charged." }
      return unless long

      also = classes_done(classes)
      { short: [ long[:short], also ].compact.join(" "),
        all: [ *who_each(lessons), "Nobody is charged.", *payers_with_credit(lessons).map { "#{_1} has the credit back." }, *also ] }
    end
    private_class_method :long_lessons

    # "Beginners' clinic on Wed 30 Dec is cancelled. Its students have been told, and nobody is
    # charged."; nil for none.
    def self.classes_done(classes)
      return if classes.empty?

      one = classes.one?
      named = classes.map { |title, starts_at, _| "#{title} on #{Copy.day(starts_at)}" }.to_sentence
      told = " #{one ? 'Its' : 'Their'} students have been told, and nobody is charged." if classes.sum { _1[2] }.positive?
      "#{named} #{one ? 'is' : 'are'} cancelled.#{told}"
    end
    private_class_method :classes_done

    # "Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec"
    def self.who(lessons) = who_each(lessons).to_sentence
    private_class_method :who

    def self.who_each(lessons)
      lessons.group_by(&:first).map { |name, group| "#{name} on #{group.map { Copy.day(_1[2]) }.uniq.to_sentence}" }
    end
    private_class_method :who_each

    def self.payers_with_credit(lessons) = lessons.select { _1.last.back_minutes.positive? }.map { _1[1] }.uniq
    private_class_method :payers_with_credit

    # "Sarah isn't charged; Lisa has the credit back"; payers who aren't charged share one
    # clause: "Sarah Koh and Sarah Chen aren't charged".
    def self.payers(lessons)
      by_payer = lessons.group_by { _1[1] }.transform_values { |group| group.map(&:last) }
      with_credit = payers_with_credit(lessons)
      credit_only = with_credit.select { |payer| by_payer[payer].all? { _1.card_cents.zero? && _1.expired_minutes.zero? } }
      not_charged = by_payer.keys - credit_only
      [ ("#{not_charged.to_sentence} #{not_charged.size == 1 ? "isn't" : "aren't"} charged" if not_charged.any?),
        *with_credit.map { "#{_1} has the credit back" } ].compact.join("; ")
    end
    private_class_method :payers
  end
end
