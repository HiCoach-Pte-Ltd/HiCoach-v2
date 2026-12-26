require "test_helper"

# "Nothing is charged." is said only once that is known (S753). A lesson or class place is called off on Sat 12 Dec
# while HiCoach has asked for the money and has no answer: everyone reads that HiCoach is still checking the payment. So
# do they once Sarah has opened the bank's approval page. A hold nobody opened that page for can't be taken: nothing is charged.
class PaymentsNothingChargedTest < ActiveSupport::TestCase
  CHECKING = "HiCoach is still checking the payment.".freeze

  setup { travel_to t("2026-12-12 09:00") }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def day = Date.new(2026, 12, 16)

  def booked(at: "2026-12-16 10:00", **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + 1.hour, **attributes)
  end

  # A charge asked for the money, and its answer never came.
  def unanswered(subject) = waiting(subject).tap { _1.update!(status: "held", held_at: Time.current, charged_cents: 8000) }

  # The bank's approval is still to come.
  def waiting(subject)
    subject.card_payments.create!(payer: subject.payer, payment_card: subject.payer.payment_cards.active.first || give_card(subject.payer), status: "needs_action", intent_id: "int_#{SecureRandom.hex(4)}",
                                  amount_cents: 8000)
  end

  def place(learner: learners(:sarah_koh), payer: sarah)
    group_class = GroupClass.create!(coach_profile: daniel, sport: sports(:tennis), starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"),
                                     location_name: "Bishan", capacity: 2, min_students: 1, rates: { "1" => 8000, "2" => 8000 })
    group_class.places.create!(learner: learner, payer: payer, status: "confirmed")
  end

  def told(user, kind) = Notification.where(user: user, kind: kind).order(:created_at, :id).last&.body
  def page(lesson) = Student::LessonPage.new(Lesson.find(lesson.id), sarah, now: Time.current).intro
  def coach_reads(lesson) = Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call.to_json

  def student_holiday
    StudentHolidays::Set.new(daniel.user, learners: [ learners(:sarah_koh) ], coach: daniel, starts_on: day, ends_on: day, now: Time.current).call
  end

  def assert_checking(words)
    assert_includes words, CHECKING
    assert_no_match(/Nothing is charged|isn't charged/, words)
  end

  test "the coach's holiday, and one the coach sets for her" do
    { "coach_holiday" => -> { Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call },
      "student_holiday_set" => -> { student_holiday } }.each do |kind, set|
      with_payments do
        unanswered(booked)
        set.call
        assert_checking told(sarah, kind)
        assert_equal 1, told(sarah, kind).scan(CHECKING).size
      end
      Notification.delete_all
      [ CoachHoliday, StudentHoliday ].each { |holiday| holiday.update_all(starts_on: "2026-11-01", ends_on: "2026-11-01") }
    end
  end

  test "a lesson she cancels: her page, the coach's notice and page, until the answer is known" do
    with_payments do
      lesson = booked
      payment = unanswered(lesson)
      Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
      [ page(lesson), told(daniel.user, "lesson_cancelled_by_student") ].each { assert_checking _1 }
      assert_includes coach_reads(lesson), CHECKING.delete_suffix(".")
      assert_no_match(/isn't charged/, coach_reads(lesson))

      payment.update!(status: "released", settled_at: Time.current)
      assert_match(/Nothing is charged\./, page(lesson))
      assert_no_match(/still checking/, coach_reads(lesson))
    end
  end

  test "a hold nobody opened the bank's page for: nothing is charged, in the notice, on her page and for the coach" do
    with_payments do
      lesson = booked
      waiting(lesson)
      waiting(place)
      student_holiday
      assert_match(/Nothing is charged\.\z/, told(sarah, "student_holiday_set"))
      assert_match(/Nothing is charged\./, page(lesson))
      assert_match(/isn't charged/, coach_reads(lesson))
    end
  end

  test "she opened the bank's page and then cancels: still checking, for her and the coach, until it is let go" do
    give_card(sarah)
    with_payments do
      lesson = booked
      gone = place
      Payments::Approval.new(lesson, sarah, now: Time.current).start
      Payments::ClassApproval.new(gone, sarah, now: Time.current).start
      assert_equal [ "needs_action" ] * 2, [ lesson, gone ].map { _1.reload.card_payments.sole.status }
      gone.update!(status: "cancelled", cancelled_at: Time.current)
      assert CardPayment.maybe_taken?(gone)

      Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
      [ page(lesson), told(daniel.user, "lesson_cancelled_by_student") ].each { assert_checking _1 }
      travel 10.minutes
      CardHoldsJob.perform_now
      assert_match(/Nothing is charged\./, page(lesson))
    end
  end

  test "a lesson called off because she didn't approve in time: the bank was asked, so nothing is charged" do
    with_payments do
      lesson = booked(status: "cancelled")
      waiting(lesson)
      Cancellation.create!(lesson: lesson, reason: "failed_hold", detail: Cancellation::NOT_APPROVED, inside_window: false, cancelled_at: Time.current)
      assert_match(/didn't approve the payment in time\. Nothing is charged\./, page(lesson))
    end
  end

  test "a request the coach declines, and one HiCoach cancels with the account" do
    with_payments do
      asked = create_request(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
      unanswered(asked)
      note = Notification.new(user: sarah, kind: "booking_declined", lesson: asked, data: {}, created_at: Time.current)
      assert_checking Push::Words.new(note).message.body

      lesson = booked(at: "2026-12-17 10:00")
      unanswered(lesson)
      Admin::AccountSwitches.off(sarah, reason: "Asked to be shut out", by: users(:nina), now: Time.current)
      off = Notification.where(user: daniel.user, kind: SwitchedOff::NOTICE)
      [ page(lesson), off.find_by!(lesson: lesson).body ].each { assert_checking _1 }
      assert_no_match(/Nothing is charged/, coach_reads(lesson))
    end
  end

  test "weekly lessons HiCoach cancels with the account, one of them with no answer yet: the coach's one notice" do
    with_payments do
      unanswered(lessons(:chloe_dec_19))
      Admin::AccountSwitches.off(users(:lisa), reason: "Asked to be shut out", by: users(:nina), now: Time.current)
      assert_checking Notification.find_by!(user: daniel.user, kind: SwitchedOff::NOTICE, recurring_series: recurring_series(:chloe_saturdays)).body
    end
  end

  test "a class place: still checking in the coach's holiday for her" do
    with_payments do
      unanswered(place)
      student_holiday
      assert_checking told(sarah, "student_holiday_set")
    end
  end

  test "a class place whose money was taken and is with her bank: nothing about money" do
    with_payments do
      paid = waiting(place)
      paid.update!(status: "held", held_at: Time.current, taken_early_at: Time.current, charged_cents: 8000)
      paid.card_disputes.create!(airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 8000, opened_at: Time.current)
      student_holiday
      assert_no_match(/charged|checking/, told(sarah, "student_holiday_set"))
    end
  end

  test "a place the other parent gives up: the same" do
    lisa = users(:lisa)
    with_payments do
      gone = place(learner: learners(:chloe), payer: lisa)
      GuardianLink.create!(parent: sarah, learner: gone.learner)
      unanswered(gone)
      GroupClasses::Leave.new(gone.group_class, sarah, learner_id: gone.learner_id, scope: "this_class", now: Time.current).call
      assert_checking told(lisa, "class_left_by_parent")
    end
  end
end
