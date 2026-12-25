module Student
  # What is said when asking for lessons uses up a package that renews by itself, by the booking page and by a skipped
  # week's, so the two always agree. renewals: Packages::Renewals, or nil.
  module RenewalLine
    # "This uses the last of your package's credit, so it renews once Daniel accepts: S$160 is then taken from your
    # card." With lessons the credit pays only in part: "... The new credit then pays for the other 15 min, in place of
    # your card." (Credits::TopUp). card_minutes: what the card would pay of the lessons asked for
    # (Lessons::Payment#card_minutes). nil when nothing renews.
    def self.words(renewals, coach_first_name, card_minutes:)
      each = renewals&.each_cents
      return if each.blank?

      renews = renewals.several? ? "packages' credit, so they renew" : "package's credit, so it renews#{" #{times(each)}" if each.many?}"
      "This uses the last of your #{renews} once #{coach_first_name} accepts: " \
        "#{renewals.known? ? sum(each) : "at most #{Copy.money(renewals.most_cents)} in all"} is then taken from your card." \
        "#{" The new credit then pays for the other #{Copy.duration(card_minutes)}, in place of your card." if card_minutes.positive?}"
    end

    def self.times(each) = each.size == 2 ? "twice" : "#{each.size} times"
    def self.sum(each) = each.uniq.one? && each.many? ? "#{each.size} x #{Copy.money(each.first)}" : "#{Copy.money(each.sum)}#{' in all' if each.many?}"
  end
end
