module Coach
  # Next month's forecast on the "Earnings" screen: what lessons already booked, and weekly lessons
  # whose weeks aren't made yet (WeeksAhead), would pay after HiCoach's fee, less the ones students'
  # holidays take out. Requests waiting for an answer don't count.
  class NextMonth
    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now.in_time_zone
      @from = @now.beginning_of_month + 1.month
      @range = @from...(@from + 1.month)
    end

    # {month, title, rows: [{label, cents, line}], note}, or nil when nothing is planned.
    def call
      expected = ExpectedEarnings.new(@coach, now: @now)
      weekly, other = expected.lessons(@range).partition { |lesson, _| lesson.recurring_series_id }
      weekly_cents = total(weekly) + weeks.to_come.sum(&:cents)
      other_cents = total(other) + expected.class_cents(@range)
      away_cents = weeks.away.sum(&:cents)
      rows = [ row("Weekly lessons", weekly_cents + away_cents), row("Other lessons and classes", other_cents),
               row("Students on holiday", -away_cents) ].reject { _1[:cents].zero? }
      return if rows.empty?

      { month: @from.strftime("%Y-%m"), title: "#{month} looks like #{Copy.money(weekly_cents + other_cents)}", rows: rows, note: away_note }
    end

    private

    def weeks = @weeks ||= WeeksAhead.new(@coach, range: @range)
    def month = @from.strftime("%B")
    def total(list) = list.sum { |_, cents| cents }
    def row(label, cents) = { label: label, cents: cents, line: Copy.signed_money(cents) }

    # "Lisa and Marcus are away for part of January."
    def away_note
      names = weeks.away.map { Copy.first_name(_1.learner.name) }.uniq.sort
      return if names.empty?

      Copy.sentences("#{names.to_sentence(two_words_connector: ' and ', last_word_connector: ' and ')} #{names.one? ? 'is' : 'are'} away for part of #{month}.")
    end
  end
end
