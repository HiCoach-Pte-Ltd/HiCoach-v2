module Student
  # The money words on "Your card", hicoach.app/account/card (design/student, Card-owed; spec, "A lesson that is
  # still unpaid"), so the page works none out. owed: the payer's UnpaidCharges still owing.
  class CardPage
    def initialize(owed)
      @owed = owed
    end

    # The amber box's heading, as the drawing has it: "S$80 to pay".
    def owed_title = "#{total} to pay"

    def pay_button = "Pay #{total} now"

    # "S$80 for your lesson on Thu 10 Dec, 10:00 am isn't paid: your card was declined."
    def line(charge)
      "#{Copy.money(charge.amount_cents)} for your #{charge.noun} on #{Copy.day_time(charge.occasion.starts_at)} isn't paid: #{charge.why}."
    end

    private

    def total = Copy.money(@owed.sum(&:amount_cents))
  end
end
