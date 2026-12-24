require "test_helper"

# The student approved the payment with their bank and closed the app, and Airwallex's message about it was lost
# (Payments::AskApprovals). The jobs ask before they cancel, let go or call unpaid. Sarah Koh's lesson with Daniel is
# Tue 15 Dec, 10 am, S$80, so its hold must be there by Mon 14 Dec, 10 am.
class AskApprovalsTest < ActiveJob::TestCase
  def sarah = users(:sarah_koh)
  def deadline = t("2026-12-14 10:00")
  def ends = t("2026-12-15 11:00")
  # Booked on Sat 12 Dec: a lesson accepted or moved later waits from then (AskApprovals#wait_for_hold?).
  def booked(**attributes) = travel_to(t("2026-12-12 09:00")) { create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: ends, **attributes) }
  def told(user, kind) = Notification.where(user: user, kind: kind).count
  def cents(lesson) = CoachEarning.where(lesson: lesson).sum(:amount_cents)

  def jobs(at) = travel_to(at) { [ CardChargesJob, CardHoldsJob, ClassPaymentsJob ].each(&:perform_now) }

  # The bank wants to approve the hold, and the student opens Airwallex's form for it. Returns the payment's id there.
  def open_form(fake, lesson, at: t("2026-12-12 10:00"))
    fake.needs_action = true
    jobs(at)
    fake.needs_action = false
    travel_to(at + 1.minute) { Payments::Approval.new(lesson.reload, sarah, now: Time.current).start.fetch(:intent_id) }
  end

  # The lesson ended with a card that said no, and the student opens the form to pay for it.
  def unpaid_form(fake, lesson)
    fake.decline_with = "issuer_declined"
    payment = Payments::Charge.new(lesson, now: ends).call
    lesson.update!(status: "completed")
    Payments::Unpaid.record(lesson, payment, now: ends)
    fake.decline_with = nil
    travel_to(ends + 1.hour) { Payments::Approval.new(lesson.reload, sarah, now: Time.current).start.fetch(:intent_id) }
  end

  def group_class
    CoachSport.find_or_create_by!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 1, title: "Clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
    travel_to(t("2026-12-12 08:45")) { GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: Time.current).call }
  end

  # Sarah has a place, and its hold waits for the bank. Returns the place and the payment's id at Airwallex.
  def place_form(fake, made = group_class)
    place = made.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    fake.needs_action = true
    jobs(t("2026-12-12 10:00"))
    fake.needs_action = false
    [ place, travel_to(t("2026-12-12 10:01")) { Payments::ClassApproval.new(place.reload, sarah, now: Time.current).start.fetch(:intent_id) } ]
  end

  setup { give_card(sarah) }

  test "an approved lesson goes ahead, held once, and is charged when it ends" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson))
      jobs(t("2026-12-12 10:05"))
      assert_equal "held", lesson.card_payments.order(:created_at).last.status
      jobs(deadline)
      assert_equal [ "confirmed", 1, 0 ], [ lesson.reload.status, fake.held.size, told(sarah, "lesson_hold_failed") ]
      jobs(ends)
      assert_equal [ "completed", [ 8000 ], 7612 ], [ lesson.reload.status, fake.captured.map(&:last), cents(lesson) ]
    end
  end

  test "approved a moment before the deadline, it is found at the deadline" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson, at: deadline - 5.minutes))
      jobs(deadline)
      assert_equal [ "confirmed", 1 ], [ lesson.reload.status, fake.held.size ]
    end
  end

  test "money Airwallex took as the bank approved pays for the lesson, instead of becoming credit for a cancelled one" do
    lesson = booked
    with_payments do |fake|
      fake.intent_becomes(open_form(fake, lesson), "SUCCEEDED")
      jobs(deadline)
      assert_equal [ "confirmed", 0 ], [ lesson.reload.status, CreditBatch.where(payer: sarah).count ]
      jobs(ends)
      assert_equal [ "completed", 7612, 0 ], [ lesson.reload.status, cents(lesson), UnpaidCharge.owing.where(lesson: lesson).count ]
    end
  end

  test "the message that arrives while the job is cancelling keeps the lesson and the place" do
    lesson = booked
    with_payments do |fake|
      place, class_intent = place_form(fake)
      intent = travel_to(t("2026-12-12 10:02")) { Payments::Approval.new(lesson.reload, sarah, now: Time.current).start.fetch(:intent_id) }
      [ intent, class_intent ].each do |id|
        fake.approve(id)
        Payments::Sync.new(CardPayment.find_by!(intent_id: id), now: deadline).call
      end
      assert_empty Payments::HoldFailed.new(lesson, now: deadline).call
      GroupClasses::PlaceLost.new(place, now: deadline).call
      assert_equal %w[confirmed confirmed], [ lesson.reload.status, place.reload.status ]
    end
  end

  test "with Airwallex out of reach at the deadline nothing is cancelled for 30 minutes, and an approval found then counts" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson))
      fake.down = true
      jobs(deadline)
      jobs(deadline + 25.minutes)
      assert_equal "confirmed", lesson.reload.status
      fake.down = false
      jobs(deadline + 29.minutes)
      assert_equal [ "confirmed", 1 ], [ lesson.reload.status, fake.held.size ]
    end
  end

  test "with Airwallex still out of reach after 30 minutes the lesson is cancelled, and the hold is let go once it answers" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson))
      fake.down = true
      jobs(deadline + 30.minutes)
      # They did approve it, so nobody reads that they didn't.
      assert_equal [ "cancelled", "failed_hold", "out_of_reach" ], [ lesson.reload.status, lesson.cancellation.reason, lesson.cancellation.detail ]
      assert_match "HiCoach couldn't reach the bank", Notification.find_by!(user: sarah, kind: "lesson_hold_failed").body
      fake.down = false
      jobs(deadline + 35.minutes)
      assert_empty fake.held
      assert_empty fake.captured
    end
  end

  test "never approved: the student, the coach and staff read that, and nobody is sent to their card" do
    lesson = booked
    with_payments do |fake|
      open_form(fake, lesson)
      place, = place_form(fake)
      jobs(deadline)
      jobs(Payments::ClassHold.deadline(place.group_class))

      assert_equal [ "cancelled", "not_approved" ], [ lesson.reload.status, lesson.cancellation.detail ]
      assert_equal [ "cancelled", "not_approved" ], [ place.reload.status, place.cancelled_reason ]
      said = ->(kind) { Notification.where(kind: kind).index_by(&:user).values_at(sarah, users(:daniel)).map(&:body) }
      assert_equal [ "You didn't approve the payment in time, so your lesson with Daniel on Tue 15 Dec, 10:00 am is cancelled. Nothing was charged. You can book it again.",
                     "Sarah's payment wasn't approved in time, so the lesson with Sarah Koh on Tue 15 Dec, 10:00 am is cancelled. Nothing was charged." ],
                   said.call("lesson_hold_failed")
      student, coach = said.call("class_place_lost")
      assert_match(/\AYou didn't approve the payment for your place in .+ in time, so it's given up\. Nothing was charged\. You can join again if there is still space\.\z/, student)
      assert_match(/\ASarah's payment wasn't approved in time, so Sarah's place in .+ is given up\.\z/, coach)

      assert_equal "This lesson was cancelled because you didn't approve the payment in time. Nothing is charged.",
                   Student::LessonPage.new(lesson, sarah, now: deadline).intro
      assert_equal "The lesson was cancelled because the payment wasn't approved in time.",
                   Coach::LessonDetails.new(lesson.coach_profile, lesson, now: deadline).call.dig(:payment, :note)
      assert_equal "the money couldn't be held on the card: the payment wasn't approved with the bank in time",
                   Admin::Reasons.cancelled("failed_hold", lesson.cancellation.detail)
    end
  end

  # The payer's words, then the coach's.
  def said(kind) = Notification.where(kind: kind).index_by(&:user).values_at(sarah, users(:daniel)).map(&:body)
  def paid(subject) = Student::PaymentLine.new(subject.class.find(subject.id), sarah).call

  test "money that may have been taken, with Airwallex out of reach: nobody reads that nothing was charged until it is known" do
    lesson = booked
    with_payments do |fake|
      place, class_intent = place_form(fake)
      intent = travel_to(t("2026-12-12 10:02")) { Payments::Approval.new(lesson.reload, sarah, now: Time.current).start.fetch(:intent_id) }
      [ intent, class_intent ].each { fake.intent_becomes(_1, "SUCCEEDED") }
      fake.down = true
      at = Payments::ClassHold.deadline(place.group_class) + 30.minutes
      jobs(at)
      assert_equal %w[cancelled cancelled], [ lesson.reload.status, place.reload.status ]

      assert_equal [ "HiCoach couldn't reach the bank to hold the payment for your lesson with Daniel on Tue 15 Dec, 10:00 am, so it's cancelled. " \
                     "HiCoach is still checking the payment. You can book it again.",
                     "HiCoach couldn't reach the bank to hold Sarah's payment, so the lesson with Sarah Koh on Tue 15 Dec, 10:00 am is cancelled. " \
                     "HiCoach is still checking the payment." ], said("lesson_hold_failed")
      student, coach = said("class_place_lost")
      assert_match(/\AHiCoach couldn't reach the bank to hold the payment for your place in .+, so it's given up\. HiCoach is still checking the payment\. You can join again if there is still space\.\z/, student)
      assert_match(/\AHiCoach couldn't reach the bank to hold Sarah's payment, so Sarah's place in .+ is given up\. HiCoach is still checking the payment\.\z/, coach)

      pages = lambda do |now|
        found = Lesson.find(lesson.id)
        [ Student::LessonPage.new(found, sarah, now: now).intro, Coach::LessonDetails.new(found.coach_profile, found, now: now).call.dig(:payment, :line) ]
      end
      assert_equal [ "HiCoach couldn't reach the bank to hold the payment for this lesson, so it's cancelled. HiCoach is still checking the payment.",
                     "HiCoach is still checking the payment" ], pages.call(at)
      assert_equal [ "HiCoach is still checking the payment" ] * 2, [ lesson, place ].map { paid(_1) }

      # Heard since: the lesson's money is credit, and staff look at what was taken for the class.
      fake.down = false
      jobs(at + 1.hour)
      student, coach = pages.call(at + 1.hour)
      assert_equal "HiCoach couldn't reach the bank to hold the payment for this lesson, so it's cancelled. The S$80 already taken from your card " \
                   "came back as 1 h of credit for booked or new lessons with Daniel.", student
      assert_match "S$80 charged to Sarah's card", coach
      assert_equal "HiCoach is still checking the payment", paid(place)
      LeftOverPayment.sole.update!(settled_at: at + 2.hours)
      assert_nil paid(place)
    end
  end

  test "the same for a lesson credit paid part of: the page says what became of the money, not that nothing was charged" do
    lesson = booked(reserved_credit_minutes: 30)
    with_payments do |fake|
      fake.intent_becomes(open_form(fake, lesson), "SUCCEEDED")
      fake.down = true
      jobs(deadline + 30.minutes)
      fake.down = false
      jobs(deadline + 1.hour)
      assert_match(/so it's cancelled\. The S\$40 already taken from your card came back as 30 min of credit for booked or new lessons with Daniel\. 0\.5 credits refunded/,
                   Student::LessonPage.new(Lesson.find(lesson.id), sarah, now: deadline + 1.hour).intro)
    end
  end

  test "money that wasn't taken after all: the lesson's page says so once Airwallex answers" do
    lesson = booked
    with_payments do |fake|
      open_form(fake, lesson)
      fake.down = true
      jobs(deadline + 30.minutes)
      page = -> { Student::LessonPage.new(Lesson.find(lesson.id), sarah, now: deadline + 1.hour).intro }
      assert_match "HiCoach is still checking the payment.", page.call
      fake.down = false
      jobs(deadline + 40.minutes)
      assert_match "Nothing was charged, and nothing is wrong with your card.", page.call
    end
  end

  test "an answer that can't be read at the deadline: nobody reads that nothing was charged" do
    lesson = booked
    with_payments do |fake|
      open_form(fake, lesson)
      fake.define_singleton_method(:intent) { |_| raise KeyError, "odd" }
      travel_to(deadline + 30.minutes) { CardHoldsJob.perform_now }
      student, coach = said("lesson_hold_failed")
      assert_equal "We couldn't hold the payment for your lesson with Daniel on Tue 15 Dec, 10:00 am, so it's cancelled. " \
                   "HiCoach is still checking the payment. You can book it again.", student
      assert_equal "Sarah's payment couldn't be held, so the lesson with Sarah Koh on Tue 15 Dec, 10:00 am is cancelled. HiCoach is still checking the payment.", coach
    end
  end

  # Money taken early pays for a place still ahead (M141). Sarah gave hers up, so the money is staff's, and took it again,
  # to be paid for anew (Payments::TakenEarly.taken_again).
  def taken_then_anew(fake)
    place, intent = place_form(fake)
    fake.intent_becomes(intent, "SUCCEEDED")
    jobs(t("2026-12-12 10:10"))
    place.update!(status: "cancelled", cancelled_at: t("2026-12-12 10:12"))
    jobs(t("2026-12-12 10:15"))
    place.update!(status: "confirmed", cancelled_at: nil)
    place
  end

  { "" => [ "But S$60 was taken from your card for it. HiCoach is sorting it out.", " HiCoach is still checking the payment." ],
    " and staff have settled" => [ "You can join again if there is still space.", "" ] }.each do |settled, (theirs, coachs)|
    test "money known to be taken for a class place#{settled}, and the card then says no: nobody reads that it wasn't approved, or that nothing was charged" do
      with_payments do |fake|
        place = taken_then_anew(fake)
        fake.decline_with = "insufficient_funds"
        LeftOverPayment.sole.update!(settled_at: t("2026-12-13 10:00")) if settled.present?
        jobs(Payments::ClassHold.deadline(place.group_class))

        assert_equal %w[cancelled card], [ place.reload.status, place.cancelled_reason ]
        student, coach = said("class_place_lost")
        assert_match(/\AWe couldn't hold the payment for your place in .+, so the place is given up\. #{Regexp.escape(theirs)}\z/, student)
        assert_match(/\ASarah's payment couldn't be held, so Sarah's place in .+ is given up\.#{Regexp.escape(coachs)}\z/, coach)
        assert_equal coachs.strip.delete_suffix(".").presence.inspect, paid(place).inspect
      end
    end
  end

  test "a place that is the other parent's now: money taken from the first parent isn't said to be hers" do
    lisa = users(:lisa)
    give_card(lisa)
    with_payments do |fake|
      place, intent = place_form(fake)
      fake.intent_becomes(intent, "SUCCEEDED")
      jobs(t("2026-12-12 10:10"))
      place.update!(payer: lisa)
      fake.down = true
      2.times { |n| jobs(Payments::ClassHold.deadline(place.group_class) + (30 + n).minutes) } # the first gives the money to staff

      assert_equal %w[cancelled out_of_reach], [ place.reload.status, place.cancelled_reason ]
      Notification.where(kind: "class_place_lost").tap { assert_equal 2, _1.count }.each { assert_includes _1.body, "Nothing was charged, and nothing is wrong with" }
      assert_equal "Nothing charged", Student::PaymentLine.new(place, lisa).call
    end
  end

  test "money taken twice for a place, and staff have settled neither: the email names all of it" do
    with_payments do |fake|
      place = taken_then_anew(fake)
      first = LeftOverPayment.sole
      again = first.card_payment.dup
      again.update!(status: "needs_action", intent_id: "int_again")
      LeftOverPayment.record(again, 6000, first.why)
      GroupClasses::PlaceLost.new(place, now: Payments::ClassHold.deadline(place.group_class)).call

      assert_includes said("class_place_lost").first, "But S$120 was taken from your card for it. HiCoach is sorting it out."
    end
  end

  test "money taken twice for a place, and staff have settled one of them: the other is still looked at" do
    with_payments do |fake|
      place = taken_then_anew(fake)
      first = LeftOverPayment.sole
      first.update!(settled_at: t("2026-12-13 10:00"))
      again = first.card_payment.dup
      again.update!(status: "needs_action", intent_id: "int_again")
      LeftOverPayment.record(again, 6000, first.why)
      GroupClasses::PlaceLost.new(place, now: Payments::ClassHold.deadline(place.group_class)).call

      student, coach = said("class_place_lost")
      assert_includes student, "But S$60 was taken from your card for it. HiCoach is sorting it out."
      assert_includes coach, "HiCoach is still checking the payment."
      assert_equal "HiCoach is still checking the payment", paid(place)
    end
  end

  test "a bank that asks only at the deadline: nobody reads that they didn't approve in time" do
    lesson = booked
    with_payments do |fake|
      fake.needs_action = true
      jobs(deadline)
      assert_equal [ "cancelled", nil ], [ lesson.reload.status, lesson.cancellation.detail ]
    end
  end

  # Moved at noon on Sat 12 Dec, past its deadline already, with an approval nobody has heard of and Airwallex out of reach.
  def assert_decided(starts:, kept:, cancelled:)
    lesson = booked
    with_payments do |fake|
      intent = open_form(fake, lesson)
      travel_to(t("2026-12-12 12:00")) { lesson.update!(starts_at: t(starts), ends_at: t(starts) + 1.hour) }
      fake.down = true
      jobs(t(kept))
      assert_equal "confirmed", lesson.reload.status
      jobs(t(cancelled))
      assert_equal "cancelled", lesson.reload.status

      fake.down = false
      fake.approve(intent)
      jobs(t(cancelled) + 5.minutes)
      assert_empty fake.held
    end
  end

  test "a lesson moved into its last day waits 30 minutes from then" do
    assert_decided starts: "2026-12-12 18:00", kept: "2026-12-12 12:29", cancelled: "2026-12-12 12:30"
  end

  test "one that starts sooner than that is decided 10 minutes before it starts" do
    assert_decided starts: "2026-12-12 12:25", kept: "2026-12-12 12:14", cancelled: "2026-12-12 12:15"
  end

  test "a payment nobody approved is still cancelled at the deadline, not later" do
    lesson = booked
    with_payments do |fake|
      open_form(fake, lesson)
      jobs(deadline - 5.minutes)
      assert_equal "confirmed", lesson.reload.status
      jobs(deadline)
      assert_equal "cancelled", lesson.reload.status
    end
  end

  %w[REQUIRES_CAPTURE SUCCEEDED].each do |became|
    test "an unpaid lesson approved afterwards is paid, once (#{became})" do
      lesson = booked
      with_payments do |fake|
        fake.approve(intent = unpaid_form(fake, lesson))
        fake.intent_becomes(intent, became)
        jobs(ends + 2.hours)
        jobs(ends + 3.hours)
        assert_equal [ true, 7612 ], [ lesson.reload.unpaid_charge.paid?, cents(lesson) ]
        assert_equal 1, lesson.card_payments.where(status: "charged").count
        assert_empty fake.held
      end
    end
  end

  test "an unpaid lesson's approval isn't let go when Airwallex fails for one answer" do
    lesson = booked
    with_payments do |fake|
      fake.approve(unpaid_form(fake, lesson))
      fake.define_singleton_method(:intent) { |_| raise Payments::Unavailable, "one bad answer" }
      jobs(ends + 80.minutes)
      fake.singleton_class.remove_method(:intent)
      assert_equal 1, fake.held.size
      jobs(ends + 85.minutes)
      assert lesson.reload.unpaid_charge.paid?
    end
  end

  test "a lesson that ends with its approval not heard of isn't called unpaid" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson))
      travel_to(ends) { CardChargesJob.perform_now }
      assert_equal [ "completed", 7612, 0 ], [ lesson.reload.status, cents(lesson), told(sarah, "lesson_unpaid") ]
    end
  end

  test "a late cancellation that is charged takes the approved money" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson))
      travel_to(deadline + 1.hour) { Lessons::CancelByStudent.new(sarah, lesson.reload, scope: "this_lesson", now: Time.current).call }
      assert lesson.reload.cancellation.charged?
      travel_to(deadline + 1.hour) { CardChargesJob.perform_now }
      assert_equal [ [ 8000 ], 0 ], [ fake.captured.map(&:last), told(sarah, "lesson_unpaid") ]
    end
  end

  # Airwallex can't say once whether the payment was approved, just as it is due.
  def asked_in_vain(fake, job, at)
    fake.define_singleton_method(:intent) do |_|
      singleton_class.remove_method(:intent)
      raise Payments::Unavailable, "one bad answer"
    end
    travel_to(at) { job.perform_now }
    assert_equal [ [], 1 ], [ fake.captured, fake.held.size ], "the approved money is still there"
    travel_to(at + 5.minutes) { job.perform_now }
  end

  test "a lesson that ended isn't called unpaid for one bad answer about its approval" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson))
      asked_in_vain(fake, CardChargesJob, ends)
      assert_equal [ [ 8000 ], "completed", 7612 ], [ fake.captured.map(&:last), lesson.reload.status, cents(lesson) ]
      assert_equal [ 0, 0 ], [ UnpaidCharge.count, told(sarah, "lesson_unpaid") ]
    end
  end

  test "nor is a late cancellation that is charged" do
    lesson = booked
    with_payments do |fake|
      fake.approve(open_form(fake, lesson))
      travel_to(deadline + 1.hour) { Lessons::CancelByStudent.new(sarah, lesson.reload, scope: "this_lesson", now: Time.current).call }
      asked_in_vain(fake, CardChargesJob, deadline + 1.hour)
      assert_equal [ [ 8000 ], 0, 0 ], [ fake.captured.map(&:last), UnpaidCharge.count, told(sarah, "lesson_unpaid") ]
    end
  end

  test "nor is a class that ended" do
    with_payments do |fake|
      _, intent = place_form(fake)
      fake.approve(intent)
      asked_in_vain(fake, ClassPaymentsJob, t("2026-12-16 09:00"))
      assert_equal [ [ 6000 ], 0, 0 ], [ fake.captured.map(&:last), UnpaidCharge.count, told(sarah, "class_unpaid") ]
    end
  end

  test "a place in a class is kept, waits as a lesson does, and is charged when the class ends" do
    with_payments do |fake|
      place, intent = place_form(fake)
      fake.approve(intent)
      fake.down = true
      by = Payments::ClassHold.deadline(place.group_class)
      jobs(by + 25.minutes)
      assert_equal "confirmed", place.reload.status
      fake.down = false
      jobs(by + 29.minutes)
      assert_equal [ "confirmed", [ 6000 ] ], [ place.reload.status, fake.held.map(&:last) ]
      jobs(t("2026-12-16 09:00"))
      assert_equal [ 6000 ], fake.captured.map(&:last)
      assert_equal 0, told(sarah, "class_place_lost")
    end
  end

  test "a place waits no longer than until the check that counts the paid places" do
    assert_operator Payments::AskApprovals::WAIT, :<, Payments::ClassHold::BEFORE_NIGHT_CHECK
  end

  test "a student who approved while joining a class and left has joined" do
    made = group_class
    with_payments do |fake|
      fake.needs_action = true
      at = t("2026-12-12 10:00")
      travel_to(at) { GroupClasses::Join.new(made, sarah, now: at, myself: true).call }
      place = made.places.sole
      assert_equal "paying", place.status
      intent = travel_to(at + 1.minute) { Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id) }
      fake.approve(intent)
      fake.down = true
      jobs(at + 20.minutes)
      assert_equal "paying", place.reload.status
      fake.down = false
      jobs(at + 25.minutes)
      assert_equal [ "confirmed", 1 ], [ place.reload.status, fake.held.size ]
    end
  end

  test "a booking's hold approved while it waits for the coach is there when the coach accepts" do
    request = booked(status: "waiting_for_coach", created_at: t("2026-12-12 09:00"))
    with_payments do |fake|
      fake.needs_action = true
      Payments::PlaceHold.new(request, now: t("2026-12-12 09:00")).call
      fake.needs_action = false
      fake.approve(request.card_payments.sole.intent_id)
      jobs(t("2026-12-12 10:00"))
      assert_equal "held", request.card_payments.sole.status
      request.update!(status: "declined")
      jobs(t("2026-12-12 10:05"))
      assert_empty fake.held, "and let go when the coach says no"
    end
  end

  test "a child's place that is the other parent's now isn't paid for by the first parent's approval" do
    lisa = users(:lisa)
    give_card(lisa)
    with_payments do |fake|
      place, intent = place_form(fake)
      fake.approve(intent)
      place.update!(payer: lisa)
      jobs(t("2026-12-12 10:10"))
      assert_equal [ lisa ], CardPayment.where(status: "held").map(&:payer)
      assert_equal 1, fake.held.size
    end
  end

  { "Airwallex can't be reached" => Payments::OutOfReach, "its answer can't be read" => KeyError }.each do |what, error|
    test "the other parent's place doesn't wait for the first parent's payment when #{what}" do
      lisa = users(:lisa)
      give_card(lisa)
      with_payments do |fake|
        place, intent = place_form(fake)
        place.update!(payer: lisa)
        real = fake.method(:intent)
        fake.define_singleton_method(:intent) { |id| id == intent ? raise(error, "odd") : real.call(id) }
        jobs(t("2026-12-12 10:10"))
        assert_equal [ [ lisa, 6000 ] ], CardPayment.where(status: "held").map { [ _1.payer, _1.amount_cents ] }
        assert_equal "confirmed", place.reload.status
      end
    end
  end

  test "money taken from the first parent for a place that is the other's now is there for staff, once, and the other's card is held" do
    lisa = users(:lisa)
    give_card(lisa)
    with_payments do |fake|
      place, intent = place_form(fake)
      fake.intent_becomes(intent, "SUCCEEDED")
      place.update!(payer: lisa)
      [ "2026-12-12 10:10", "2026-12-12 10:15", "2026-12-15 08:00" ].each { jobs(t(_1)) }
      assert_equal [ "confirmed", [ lisa ], 1 ], [ place.reload.status, CardPayment.where(status: "held").map(&:payer), fake.held.size ]
      assert_equal [ [ intent, sarah ] ], LeftOverPayment.all.map { [ _1.card_payment.intent_id, _1.card_payment.payer ] }
    end
  end

  test "one answer that can't be read doesn't stop the others" do
    lesson = booked
    other = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 14:00"), ends_at: t("2026-12-15 15:00"))
    with_payments do |fake|
      bad = open_form(fake, lesson)
      good = travel_to(t("2026-12-12 10:02")) { Payments::Approval.new(other.reload, sarah, now: Time.current).start.fetch(:intent_id) }
      [ bad, good ].each { fake.approve(_1) }
      real = fake.method(:intent)
      fake.define_singleton_method(:intent) { |id| id == bad ? raise(KeyError, "odd") : real.call(id) }
      jobs(t("2026-12-12 10:05"))
      assert_equal %w[confirmed confirmed], [ lesson.reload.status, other.reload.status ]
      assert_equal "held", CardPayment.find_by!(intent_id: good).status
    end
  end
end
