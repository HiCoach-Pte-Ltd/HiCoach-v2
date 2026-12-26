module Credits
  # What a lesson says once its credit was used or given back (spec, "What a lesson says about credit used or given
  # back", Joshua, 23 Dec 2026): "1 credit used, 9 left", "1.5 credits refunded, 10 left". left: the minutes the payer
  # could still book with right after it (lessons.credit_left_minutes), or nil when that isn't known. whose: the first
  # name of the parent who pays, for the other parent, who isn't told what is left: "1 of Lisa's credits used".
  #
  # Quarter hours are said in credits; anything else in hours and minutes, as 0.58 credit isn't a true figure
  # (Joshua, 6 Dec 2026): "35 min of credit refunded, 9 h 35 min left".
  module Said
    def self.used(minutes, left: nil, whose: nil) = line(minutes, "used", left, whose)
    def self.refunded(minutes, left: nil, whose: nil) = line(minutes, "refunded", left, whose)

    # Not booked by its last day: "2 credits expired unused".
    def self.expired(minutes) = line(minutes, "expired unused", nil, nil)

    def self.line(minutes, verb, left, whose)
      [ "#{amount(minutes, whose)} #{verb}", ("#{number(left) || Copy.duration(left)} left" if left && !whose) ].compact.join(", ")
    end
    private_class_method :line

    # Credit still to come: "1 credit", "35 min of credit".
    def self.to_come(minutes) = amount(minutes, nil)

    def self.amount(minutes, whose)
      credits = number(minutes)
      return "#{Copy.duration(minutes)} of #{"#{whose}'s " if whose}credit" unless credits

      whose ? "#{credits} of #{whose}'s credits" : "#{credits} #{credits == '1' ? 'credit' : 'credits'}"
    end
    private_class_method :amount

    # 60 -> "1", 90 -> "1.5", 75 -> "1.25"; nil for 35.
    def self.number(minutes) = (format("%g", minutes / 60.0) if (minutes % 15).zero?)
    private_class_method :number
  end
end
