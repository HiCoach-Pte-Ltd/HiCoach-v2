require "support/paid_pages"

# Every sum on staff's pages, compared to the cent with the lessons, card payments and transfers under it: Payouts, the
# promo codes HiCoach pays for, a student's "Spent", "Owes" and credit left, Unpaid lessons, Disputes and Disagreements.
# Staff's page of the coach is compared by BooksAgree. No page adds up HiCoach's own fees, so there is none to compare.
module StaffTotals
  # airwallex: the test's Airwallex, what the cards and the banks really moved. wallet: what the coach reads now.
  def staff_totals_agree(at, airwallex, wallet)
    payouts_page_agrees(airwallex, wallet)
    promo_codes_page_agrees
    spent_agrees(at, airwallex)
    owed_agrees
    credit_agrees(at)
    disputes_page_agrees
    disagreements_page_agrees(wallet)
  end

  private

  # What the coach earned is in the wallet, on this page, or was paid by the bank.
  def payouts_page_agrees(airwallex, wallet)
    get "/admin/payouts"
    to_send, later, sending = [ "Payouts to send now", "Payouts for a later Sunday", "Payouts with Airwallex" ].map { column(_1, "Amount").sum }
    waiting = column("Payouts to send now", "Amount", having: "Waits: new bank account").sum
    if (total = css_select("#approve > p strong")[1]) then assert_equal to_send - waiting, cents_of(total.text), "This list comes to"
    else assert_equal [ 0, 1 ], [ to_send - waiting, response.body.scan(/Nothing to send\.|None of the payouts below can be sent yet/).size ]
    end
    assert_equal wallet["on_the_way"]&.fetch("amount_cents").to_i, to_send + later + sending, "what the coach reads is on the way"
    paid = airwallex.payouts.values.select { _1[:state] == "PAID" }.sum { _1[:amount_cents] }
    assert_equal CoachEarning.where(coach_profile: coach).sum(:amount_cents),
                 wallet["available_cents"] + wallet["pending_cents"] + to_send + later + sending + paid, "earned: in the wallet, on the Payouts page or paid"
  end

  # For each lesson with the code: the coach's share of the full price, less their share of what the student pays.
  # The code takes at most S$80 off.
  def promo_codes_page_agrees
    get "/admin/promo_codes"
    PromoCode.hicoach.each do |code|
      paid = Lesson.where(promo_code: code, status: "completed").sum do |lesson|
        full = Lesson.price_cents_for(lesson.rate_cents, lesson.duration_minutes)
        lesson.fee.coach_receives_cents(full) - lesson.fee.coach_receives_cents(full - [ full * code.percent_off / 100, 80_00 ].min)
      end
      assert_equal paid, column("HiCoach's codes", "Paid to coaches", having: code.code).sole, "paid to coaches for #{code.code}"
    end
  end

  # Every year's "Spent" together is what the cards paid, less what went back to them.
  def spent_agrees(at, airwallex)
    back = CardRefund.all.reject(&:failed?).sum(&:amount_cents) + CardDispute.all.sum { _1.refunded_cents + (_1.money_taken? ? _1.amount_cents : 0) } +
           Disagreement.sum(:by_hand_cents)
    by_year = (2026..at.year).map { Admin::Students::Page.new(sarah, now: [ at, Time.zone.local(_1).end_of_year ].min).spent_cents }
    assert_equal airwallex.captured.sum(&:last) - back, by_year.sum, "Spent"
    assert_equal by_year.sum, PaidPages.moved_cents(sarah), "the student's own Payments page"
    get "/admin/students/#{sarah.id}"
    assert_equal by_year.last, cents_of(css_select("#year strong").last.text), "Spent, this year"
  end

  # A lesson that went ahead is owed for until its card pays, staff mark it paid or HiCoach decides it isn't owed; so is
  # the credit used from a package whose payment the bank has.
  def owed_agrees
    lessons = Lesson.where(payer: sarah, status: "completed", promo_code_id: nil, reserved_credit_minutes: 0).sum do |lesson|
      settled = UnpaidCharge.where(lesson: lesson).where.not(paid_at: nil).exists? || lesson.card_payments.exists?(status: "charged")
      settled ? 0 : Lesson.price_cents_for(lesson.rate_cents, lesson.duration_minutes)
    end
    packages = PackagePurchase.where(payer: sarah).sum do |purchase|
      next 0 if purchase.card_disputes.none?(&:money_taken?) || UnpaidCharge.where(package_purchase: purchase).where.not(paid_at: nil).exists?

      purchase.hour_cents * CreditUse.where(credit_batch: purchase.credit_batch, status: "used").sum(:minutes) / 60
    end
    get "/admin/students/#{sarah.id}"
    page = css_select("#owed li").sum { cents_of(_1.text[/S\$[\d,.]*\d/]) }
    get "/admin/unpaid_lessons"
    unpaid = column("Unpaid", "Owed").sum
    get "/admin/students", params: { q: sarah.email }
    list = column("Students", "Owes").sum
    assert_equal [ lessons + packages ] * 3, [ page, unpaid, list ], "owed: the student's page, Unpaid lessons and the list"
  end

  # Credit left is what was bought or given, less what lessons took and what a dispute holds, until its last day.
  def credit_agrees(at)
    left = CreditBatch.where(payer: sarah).select { _1.expires_on >= at.to_date }.sum do |batch|
      batch.minutes - CreditUse.where(credit_batch: batch).where.not(status: "returned").sum(:minutes) -
        CardDispute.where(package_purchase_id: batch.package_purchase_id).where.not(package_purchase_id: nil).select(&:money_taken?).sum(&:credit_minutes)
    end
    get "/admin/students", params: { q: sarah.email }
    assert_equal left.positive? ? [ "#{Copy.duration(left)} of tennis with Daniel Reyes" ] : [],
                 cells("Students", "Credit left").flat_map { _1.text.scan(/[^,]+ of tennis with [^,]+/) }.map(&:squish), "credit left"
  end

  def disputes_page_agrees
    get "/admin/disputes"
    assert_equal CardDispute.sum(:amount_cents), (column("Open disputes", "Disputed") + column("Disputes that are over", "Disputed")).sum, "disputed"
  end

  # What waits for the coach while HiCoach decides is what the wallet still holds back for that lesson.
  def disagreements_page_agrees(wallet)
    get "/admin/disagreements"
    waiting = css_select("section[id^=disagreement-]").sum { cents_of(_1.text[/(S\$[\d,.]*\d) waits for/, 1] || "S$0") }
    assert_equal wallet["pending_cents"], waiting, "what waits for the coach" if Disagreement.undecided.exists?
  end

  # The cells under a heading of the page's table with this name; the first sum in each.
  def cells(table, heading, having: "")
    rows = css_select("[aria-label=\"#{table}\"] tr")
    at = rows.first&.css("th")&.index { _1.text == heading } or return []
    rows.drop(1).select { _1.text.include?(having) }.map { _1.css("td")[at] }
  end

  def column(...) = cells(...).map { cents_of(_1.text[/S\$[\d,.]*\d/] || "S$0") }
end
