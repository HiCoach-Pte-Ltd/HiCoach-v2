# What a login's "Payments" page says a card and PayNow paid, less what went back, in all its years.
module PaidPages
  def self.moved_cents(user)
    Student::PaymentHistory.new(user).years.sum do |year|
      Student::PaymentHistory.new(user, year: year).months.flat_map(&:rows).select { %i[card paynow].include?(_1.way) }.sum(&:cents)
    end
  end
end
