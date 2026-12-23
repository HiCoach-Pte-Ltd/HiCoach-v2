module Coach
  # The wording of the coach skipping a series week.
  module SeriesWeekSkipLines
    # "Ravi Nair's Mon 18 Jan lesson is skipped. Ravi Nair is told and can pick another time for that week."
    # Several: "Ravi Nair's Mon 18 Jan, Mon 25 Jan and Mon 1 Feb lessons are skipped. Ravi Nair is told
    # and can pick another time for each of those weeks."
    # points: the penalty points it gave: "... You got 1 penalty point."
    def self.skipped(learner_name:, payer_name:, starts_at:, points: 0)
      days = Array(starts_at).map { Copy.day(_1) }
      line = if days.one?
        "#{learner_name}'s #{days.first} lesson is skipped. #{payer_name} is told and can pick another time for that week."
      else
        "#{learner_name}'s #{days.to_sentence(words_connector: ', ', last_word_connector: ' and ')} lessons are skipped. " \
          "#{payer_name} is told and can pick another time for each of those weeks."
      end
      points.zero? ? line : "#{line} You got #{points == 1 ? '1 penalty point' : "#{points} penalty points"}."
    end

    # Under the weeks to pick from, once this one is ticked.
    def self.penalty(date) = "You get 1 penalty point for #{Copy.day(date)}, because the lesson is less than 24 hours away."
  end
end
