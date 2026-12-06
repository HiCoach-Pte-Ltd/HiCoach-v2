module Coach
  # The wording of the coach skipping a series week.
  module SeriesWeekSkipLines
    # "Ravi Nair's Mon 18 Jan lesson is skipped. Ravi Nair is told and can pick another time for that week."
    def self.skipped(learner_name:, payer_name:, starts_at:)
      "#{learner_name}'s #{Copy.day(starts_at)} lesson is skipped. #{payer_name} is told and can pick another time for that week."
    end
  end
end
