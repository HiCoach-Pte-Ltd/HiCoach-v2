require "support/staff_totals"

# The coach's money as each person reads it, compared to the cent: the wallet and Home in the coach app, the monthly
# graph, "Earnings", the yearly income statement and its file, the money from each student, HiCoach's staff's page
# for the coach, and every sum on their other pages (StaffTotals). Start from an empty wallet (empty_books), so every
# figure is the story's own.
module BooksAgree
  include StaffTotals

  def empty_books
    CoachEarning.delete_all
    Withdrawal.delete_all
  end

  def cents_of(text) = (text.delete("−").delete("-").delete("S$,").to_r * 100).to_i * (text.match?(/\A[-−]/) ? -1 : 1)

  # The wallet's words and figures, once every other place agrees with it at `at`.
  def books_agree(at)
    travel_to(at)
    entries = CoachEarning.where(coach_profile: coach)
    total = entries.sum(:amount_cents)
    wallet = coach_reads("wallet")
    asked_for = Withdrawal.where(coach_profile: coach).sum("amount_cents + extra_cents")
    assert_equal total, wallet["available_cents"] + wallet["pending_cents"] + asked_for, "the wallet and what was withdrawn"
    assert_equal total, wallet["earnings"].sum { _1["amount_cents"] }, "the wallet's rows"

    home = coach_reads("home")["money"]
    assert_equal wallet.values_at("available_cents", "pending_cents"), home.values_at("wallet_cents", "pending_cents"), "Home"

    months = Coach::EarningsTrend.new(coach, period: "all", now: at).call[:points].to_h { [ _1[:starts_on].first(7), _1[:cents] ] }
    assert_equal total, months.values.sum, "the monthly graph"
    years = months.keys.map { _1.first(4) }.uniq.sum do |year|
      statement = Coach::IncomeStatement.new(coach, year: year, now: at)
      statement.months.each_with_index do |month, i|
        assert_equal months.fetch(format("%s-%02d", year, i + 1), 0), month.received, "#{month.label} #{year}"
        assert_equal month.paid - month.fee, month.received
      end
      assert_equal [ statement.paid, statement.fee, statement.received ].map { format("%.2f", _1 / 100.0) }, statement.to_csv.lines.last.strip.split(",").drop(1)
      statement.received
    end
    assert_equal total, years, "the yearly statements"
    assert_equal total, Coach::StudentEarnings.new(coach).by_learner.values.sum, "the money from each student"
    by_month = entries.to_a.group_by { counts_in(_1) }.transform_values { |rows| rows.sum(&:amount_cents) }
    assert_equal by_month.reject { _2.zero? }, months.reject { _2.zero? }, "each month of the graph"
    month = by_month.fetch(at.in_time_zone.strftime("%Y-%m"), 0)
    assert_equal month, coach_reads("home")["month"]["earned_cents"].to_i, "Home, this month"
    assert_equal Copy.signed_money(month), Coach::MoneyPage.new(coach, now: at).call[:headline][:line], "Earnings, this month"

    staff_read(at)
    get "/admin/coaches/#{coach.id}"
    assert_equal wallet.values_at("available_cents", "pending_cents"), css_select("#earnings dd").first(2).map { cents_of(_1.text) }, "staff's page of the coach"
    staff_totals_agree(at, @airwallex, wallet)
    wallet
  end

  # The month an earning counts in, "2026-12": of the lesson or class for money taken as it ended (within a day), else
  # of the day it happened.
  def counts_in(earning)
    at_end = %w[lesson_charge class_month].include?(earning.source) ||
             (%w[package_credit_used promo_code promo_code_returned].include?(earning.source) && earning.lesson.status == "completed") ||
             (earning.source == "class_charge" && earning.occasion.status == "open")
    at = at_end && earning.occasion && earning.earned_at < earning.occasion.ends_at + 1.day ? earning.occasion.starts_at : earning.earned_at
    at.in_time_zone.strftime("%Y-%m")
  end

  def coach_reads(path)
    get "/api/v1/coach/#{path}", headers: auth(:daniel)
    assert_response :ok
    response.parsed_body
  end

  # Staff's sign-in lasts a while; a story spans days, so they sign in again each time.
  def staff_read(at)
    travel_to(at)
    reset!
    @staff = sign_in_approver
  end

  # What HiCoach is left with once Airwallex has moved everything: in from cards and by hand, out to cards, banks and coaches.
  def hicoach_keeps(airwallex, by_hand: 0)
    cards = airwallex.captured.sum(&:last) - airwallex.refunds.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
    taken = CardDispute.all.select(&:money_taken?).sum(&:amount_cents)
    cards + by_hand - taken - CoachEarning.where(coach_profile: coach).sum(:amount_cents)
  end
end
