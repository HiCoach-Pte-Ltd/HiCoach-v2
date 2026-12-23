require "test_helper"
require_relative "admin_test_helper"

# The panel's long money lists read what their rows need once for the page: more rows, the same number of questions to the database.
class AdminListQueriesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)

  # A finished lesson of Chloe's, paid by Lisa's card, on a day of its own.
  def finished(day, **attributes)
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-11-#{day} 10:00"), ends_at: t("2026-11-#{day} 11:00"), status: "completed", **attributes)
    CardPayment.create!(lesson: lesson, payer: lisa, payment_card: @card, status: "charged", amount_cents: 8000, charged_cents: 8000, intent_id: "int_#{day}")
    lesson
  end

  # The same, cancelled: late by Lisa, with the card charged or still to pay, or because Daniel didn't show up (coach_no_show).
  def cancelled(day, reason, charged: true)
    lesson = finished(day, status: "cancelled")
    lesson.card_payments.sole.update!(status: "released", charged_cents: nil, settled_at: lesson.ends_at) unless charged
    Cancellation.create!(lesson: lesson, reason: reason, inside_window: true, cancelled_by: lisa, cancelled_at: lesson.starts_at - 1.hour)
    lesson
  end

  # One open disagreement of each kind that is worked out in its own way.
  def one_of_each(days)
    disagree(finished(days[0]))
    disagree(cancelled(days[1], "student"))
    disagree(cancelled(days[2], "student", charged: false))
  end

  def disagree(lesson)
    Disagreement.create!(lesson: lesson, side: "student", opened_by: lisa, opened_at: lesson.ends_at + 1.hour, reason: "Daniel left early.")
  end

  # Asked twice, since the first visit also reads what the process keeps; a question asked again counts, answered from memory or not.
  def queries(path)
    get path
    assert_response :ok
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get path }
    count
  end

  setup do
    @card = give_card(lisa)
    sign_in_approver
  end

  test "Disagreements asks no more for nine open ones than for three" do
    with_payments do
      one_of_each(%w[02 03 04])
      few = queries(admin_disagreements_path)
      one_of_each(%w[05 06 07])
      one_of_each(%w[08 09 10])
      assert_equal few, queries(admin_disagreements_path)
    end
  end

  test "each open disagreement offers what it offers when it is read by itself" do
    with_payments do
      one_of_each(%w[02 03 04])
      disagree(cancelled("05", "coach_no_show", charged: false))
      give_credit(lisa, 15).update!(lesson: Lesson.find_by!(starts_at: t("2026-11-02 10:00")), source: "waiver")
      travel_to(t("2026-11-05 12:00")) do
        get admin_disagreements_path
        Disagreement.undecided.each do |it|
          alone = Disagreements::Decide.choices(Disagreement.find(it.id), now: Time.current)
          assert_equal alone, css_select("#choice-#{it.id} option").drop(1).map { [ _1.text, _1["value"] ] }
          back = Disagreements::GiveBack.new(Lesson.find(it.lesson_id), now: Time.current)
          assert_includes css_select("#disagreement-#{it.id} form").text.squish, (back.problem || back.credit_note).to_s
        end
      end
    end
  end

  test "Unpaid asks no more for ten lessons than for one" do
    owe = ->(day) { UnpaidCharge.create!(lesson: finished(day), payer: lisa, amount_cents: 8000, reason: "declined") }
    owe["02"]
    few = queries(admin_unpaid_lessons_path)
    ("03".."11").each(&owe)
    assert_equal few, queries(admin_unpaid_lessons_path)
  end
end
