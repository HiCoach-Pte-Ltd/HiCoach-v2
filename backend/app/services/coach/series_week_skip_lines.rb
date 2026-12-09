module Coach
  # The wording of the coach skipping a series week.
  module SeriesWeekSkipLines
    # "Ravi Nair's Mon 18 Jan lesson is skipped. Ravi Nair is told and can pick another time for that week."
    # Several: "Ravi Nair's Mon 18 Jan, Mon 25 Jan and Mon 1 Feb lessons are skipped. Ravi Nair is told
    # and can pick another time for each of those weeks."
    def self.skipped(learner_name:, payer_name:, starts_at:)
      days = Array(starts_at).map { Copy.day(_1) }
      return "#{learner_name}'s #{days.first} lesson is skipped. #{payer_name} is told and can pick another time for that week." if days.one?

      "#{learner_name}'s #{days.to_sentence(words_connector: ', ', last_word_connector: ' and ')} lessons are skipped. " \
        "#{payer_name} is told and can pick another time for each of those weeks."
    end
  end
end
