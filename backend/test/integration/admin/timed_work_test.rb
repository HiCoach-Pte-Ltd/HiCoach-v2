require "test_helper"
require_relative "admin_test_helper"

# The panel's Timed work page: what the last runs of the money jobs couldn't do, and what has failed for hours by name
# (Admin::TimedWork; each job's own part is in test/jobs/keeps_failures_test.rb).
class AdminTimedWorkTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def now = t("2026-12-12 15:05")

  def failed(job, record, since:, why: "error")
    [ since, now ].each { |at| JobRun.keep!(JobRun.failing_name(job, record.class.name, record.id), at: at, details: { type: record.class.name, id: record.id, why: why }) }
  end

  def cells(table) = css_select("[aria-label='#{table}'] tbody tr").map { |row| row.css("td").map { _1.text.squish } }

  test "a run in which lessons failed says how many and when, and one that went well since says that too" do
    sign_in_staff
    JobRun.keep!(JobRun.run_name("CardHoldsJob"), at: now, details: { failed_at: now.iso8601, counts: { Lesson: [ 12, 14 ], CardPayment: [ 1 ] }, stopped: false })
    JobRun.keep!(JobRun.run_name("PayoutsJob"), at: now, details: { failed_at: (now - 1.hour).iso8601, counts: { Payout: [ 1, 3 ] }, stopped: false })
    JobRun.keep!(JobRun.run_name("CardRefundsJob"), at: now, details: {})
    with_payments { travel_to(now) { get admin_timed_work_path } }

    rows = cells("The last runs").index_by(&:first)
    assert_equal [ "Card holds", "Sat 12 Dec 2026, 3:05 pm", "12 of 14 lessons and 1 hold failed", "The last run" ], rows["Card holds"]
    assert_equal [ "Payouts", "Sat 12 Dec 2026, 3:05 pm", "Nothing failed", "1 of 3 payouts failed, Sat 12 Dec 2026, 2:05 pm" ], rows["Payouts"]
    assert_equal [ "Refunds", "Sat 12 Dec 2026, 3:05 pm", "Nothing failed", "" ], rows["Refunds"]
    assert_equal [ "Lesson charges", "Not yet", "", "" ], rows["Lesson charges"]
    # "pm" stays on its hour's line in a narrow column.
    assert_equal [ "Sat 12 Dec 2026, 3:05\u00a0pm" ], css_select(".admin-when").map(&:text).uniq - [ "Not yet" ]
    assert_select ".admin-empty", "Nothing has been failing that long."
    assert_select "nav#admin-nav a", "Timed work"
  end

  test "every kind of record that failed for hours is named with a link, and the panel's link counts them" do
    sign_in_staff
    lisa, daniel = users(:lisa), coach_profiles(:daniel)
    lesson = lessons(:chloe_dec_19)
    hold = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: give_card(lisa), status: "held", amount_cents: 8000, intent_id: "int_1")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-14T15:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2, min_students: 2,
               title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: now).call
    place = GroupClassPlace.create!(group_class: group_class, learner: lesson.learner, payer: lisa, status: "confirmed")
    purchase = PackagePurchase.create!(coach_profile: daniel, sport: sports(:tennis), payer: lisa, hours: 10, price_cents: 95_500, expiry_weeks: 4, payout: "per_lesson",
                                       package: Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, expiry_weeks: 4))
    withdrawal = Coach::Withdraw.new(daniel, now: t("2026-12-12 08:45")).call && daniel.withdrawals.last
    payout = Payout.create!(withdrawal: withdrawal, staff: lisa, amount_cents: 139_956, recipient_id: "ben_1", request_id: "r1", bank: "dbs", last4: "4321", status: "starting")
    refund = CardRefund.create!(card_payment: hold, amount_cents: 3000)

    dispute = CardDispute.create!(airwallex_id: "dst_1", card_payment: hold, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 8000, opened_at: now - 1.day)

    long_ago = now - 3.hours
    lesson_words = "Lesson on Sat 19 Dec 2026, #{lesson.starts_at.in_time_zone.strftime("%-l:%M %P")}, #{lesson.learner.name} with #{daniel.user.name}"
    class_words = "Beginners' clinic on Mon 14 Dec 2026, 3:00 pm, by #{daniel.user.name}"
    expected = {
      [ "CardHoldsJob", lesson ] => [ lesson_words, admin_lesson_path(lesson) ],
      [ "CardHoldsJob", hold ] => [ "Hold of S$80: #{lesson_words}", admin_lesson_path(lesson) ],
      [ "ClassPaymentsJob", group_class ] => [ class_words, admin_group_class_path(group_class) ],
      [ "ClassPaymentsJob", place ] => [ "#{lesson.learner.name}'s place: #{class_words}", admin_group_class_path(group_class) ],
      [ "PackageCreditsJob", purchase ] => [ "#{purchase.title}, bought by #{lisa.name} from #{daniel.user.name}", admin_student_path(lisa) ],
      [ "PackageCreditsJob", daniel ] => [ daniel.user.name, admin_coach_path(daniel) ],
      [ "PackageCreditsJob", lisa ] => [ lisa.name, admin_student_path(lisa) ],
      [ "CardRefundsJob", refund ] => [ "Refund of S$30: #{lesson_words}", admin_lesson_path(lesson) ],
      [ "PayoutsJob", payout ] => [ "Payout of S$1,399.56 to #{daniel.user.name}", admin_coach_path(daniel) ],
      [ "DisputesJob", dispute ] => [ "Dispute dst_1 of #{lisa.name}'s payment to #{daniel.user.name}", admin_disputes_path ]
    }
    expected.each_key { |job, record| failed(job, record, since: long_ago, why: record == hold ? "airwallex" : "error") }
    failed("CardChargesJob", lesson, since: now - 2.hours)

    with_payments { travel_to(now) { get admin_timed_work_path } }
    shown = css_select("[aria-label='Failing for hours'] tbody tr").map { |row| [ row.at_css("td").text.squish, row.at_css("td a")["href"] ] }
    assert_equal expected.values.sort, shown.sort
    assert_includes cells("Failing for hours"), [ "Hold of S$80: #{lesson_words}", "Card holds", "Sat 12 Dec 2026, 12:05 pm", "Sat 12 Dec 2026, 3:05 pm", "Airwallex didn't answer, or refused" ]
    # Whom to tell, as the staff handbook says.
    assert_select "p.admin-hint", "Trying again hasn't helped so far. Send Joshua the name and the times today."
    assert_select "nav#admin-nav a", "Timed work (10)"
    assert_equal "Menu (#{10 + css_select("nav#admin-nav a").sum { _1.text.start_with?("Timed work") ? 0 : _1.text[/\((\d+)\)/, 1].to_i }})", css_select("#admin-menu").text
  end

  test "signed out, the page asks to sign in" do
    get admin_timed_work_path
    assert_redirected_to admin_sign_in_path
  end
end
