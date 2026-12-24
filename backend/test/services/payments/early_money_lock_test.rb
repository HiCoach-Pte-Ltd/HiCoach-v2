require "test_helper"
require "support/at_once"

# Money Airwallex took early becomes credit under the coach's lock, as all credit is given (Payments::TakenEarly.let_go
# and accept). So whatever happens to the lesson, or to the account of whoever paid, comes before or after it, and the
# money is the lesson's or credit, once.
class EarlyMoneyLockTest < ActiveSupport::TestCase
  include AtOnce

  LESSON = "2027-01-07 10:00".freeze

  # Each side named stops just before it calls target.name, until told to go on.
  def stopping(target, name, side)
    arrived, go = Queue.new, gate
    real = target.method(name)
    target.stub(name, lambda { |*args, **options, &block|
      if Thread.current[:side] == side
        Thread.current[:side] = nil
        arrived << true
        go.pop
      end
      real.call(*args, **options, &block)
    }) { yield -> { assert arrived.pop(timeout: 15), "#{side} never got there" }, -> { go << true } }
  end

  def as(name, &act)
    side do
      Thread.current[:side] = name
      act.call
    end
  end

  # The first stops in the middle, as the money is about to become credit; the second waits for Mia's lock meanwhile.
  def in_the_middle(first, second, target: Payments::TakenEarly, name: :to_credit)
    @answers = Queue.new
    stopping(target, name, :first) do |arrived, go_on|
      one = as(:first, &first)
      arrived.call
      two = as(:second, &second)
      wait_until("the other waits for Mia's lock") { waiting_for_a_coach == 1 }
      go_on.call
      answers(one, two)
    end
  end

  # A new student's lesson link, which Ann has open: her bank took the S$80 for it.
  def link_ann_paid
    params = { student: { new: true }, starts_at: t(LESSON).iso8601, duration_minutes: 60, repeats: false, place_chosen_by: "coach",
               location_name: "Condo court", court_booker: "student" }
    @link = LessonLinks::Create.new(mia, ActionController::Parameters.new(params), now: now).call
    hear(open_screen(@link.first_lesson))
  end

  def open_screen(lesson) = Payments::Approval.new(lesson, ann, now: now).start.fetch(:intent_id)

  def hear(intent)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
  end

  def confirm(user) = LessonLinks::Confirm.new(LessonLink.find(@link.id), user, now: now, learner_name: user.name).call
  def close_account = Identity::CloseAccount.new(ann, now: now).close!("CLOSE")
  def early = CardPayment.where.not(taken_early_at: nil).sole
  def credit = CreditBatch.where(payer: @ann).map { [ _1.source, _1.minutes, _1.left_minutes ] }

  # --- closing the account of whoever paid ---------------------------------------------------------------

  test "Ben takes the lesson Ann had paid for, and she closes her account as that money becomes credit: it stays open" do
    link_ann_paid
    told = in_the_middle(-> { confirm(ben) }, -> { close_account })
    assert_includes told, "Something is still outstanding, so your account can't be closed yet."
    assert_nil ann.closed_at
    assert_equal [ "credited", [ [ "taken_early", 60, 60 ] ] ], [ early.status, credit ]
  end

  test "she closes her account first: the money becomes credit once, and staff are told" do
    link_ann_paid
    assert_equal [ :done, :done ], in_the_middle(-> { close_account }, -> { confirm(ben) }, target: Identity::Access, name: :shut!)
    assert ann.closed_at
    assert_equal [ "credited", [ [ "taken_early", 60, 60 ] ] ], [ early.status, credit ]
    assert_equal [ ann ], Student::CloseAccount.for_staff(now: now).map(&:user)
  end

  # --- the lesson, meanwhile -------------------------------------------------------------------------------

  { "Ben's press first" => :itself, "Mia first" => :reverse }.each do |first, order|
    test "Mia takes the link back as Ben's press makes Ann's money credit, #{first}: it is credit once" do
      link_ann_paid
      closes = -> { CoachLock.with(mia) { LessonLinks::Close.call(@link.first_lesson.reload, kind: "link_withdrawn", now: now) } }
      in_the_middle(*[ -> { confirm(ben) }, closes ].public_send(order))
      assert_equal "cancelled", @link.first_lesson.reload.status
      assert_equal [ "credited", [ [ "taken_early", 60, 60 ] ] ], [ early.status, credit ]
    end
  end

  test "Mia takes the link back as Ben's press lets Ann's money go: Ann is told once that it came back" do
    link_ann_paid
    @answers = Queue.new
    stopping(Payments::TakenEarly, :let_go, :ben) do |arrived, go_on|
      bens = as(:ben) { confirm(ben) }
      arrived.call
      mias = as(:mia) { CoachLock.with(mia) { LessonLinks::Close.call(@link.first_lesson, kind: "link_withdrawn", now: now) } }
      mias.join(15)
      go_on.call
      answers(bens, mias)
    end
    assert_equal [ "credited", [ [ "taken_early", 60, 60 ] ] ], [ early.status, credit ]
    assert_equal 1, Notification.where(user: @ann, kind: "link_money_back").count
  end

  # Ben's press has seen that the time is free and is letting Ann's money go, when Ann confirms.
  test "Ann confirms as Ben's press lets her money go: it pays for her lesson, and isn't credit" do
    link_ann_paid
    @answers = Queue.new
    stopping(Payments::TakenEarly, :let_go, :ben) do |ben_arrived, ben_goes_on|
      stopping(Chat::Live, :card, :ann) do |ann_arrived, ann_goes_on|
        bens = as(:ben) { confirm(ben) }
        ben_arrived.call
        anns = as(:ann) { confirm(ann) }
        ann_arrived.call
        ben_goes_on.call
        wait_until("Ben waits for Mia's lock") { waiting_for_a_coach == 1 }
        ann_goes_on.call
        assert_equal 1, answers(bens, anns).count(:done)
      end
    end
    assert_equal [ "confirmed", ann ], @link.first_lesson.reload.then { [ _1.status, _1.payer ] }
    assert_equal [ "held", [] ], [ early.status, credit ]
    travel_to t("2027-01-07 11:05")
    2.times { CardChargesJob.perform_now }
    assert_equal [ [ "charged", 8000 ] ], CardPayment.where(payer: @ann).pluck(:status, :charged_cents)
    assert_equal [ "lesson_charge" ], earnings.pluck(:source)
  end

  # Ann's lesson of 14 Jan was made two hours while her bank's screen was open, so the S$80 is let go: it is credit that
  # pays its part. The server stopped before that, and the next job does it.
  def longer_than_paid
    ask(@ann, "2027-01-14 10:00")
    accept(@ann, "2027-01-14 10:00")
    travel_to t("2027-01-09 09:00")
    @week = Lesson.find_by!(payer: @ann, starts_at: t("2027-01-14 10:00"))
    intent = open_screen(@week)
    Admin::ChangeLesson.call(@week, by: staff, now: now, reason: "She asked", minutes: 120)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::TakenEarly.record(CardPayment.find_by!(intent_id: intent), 8000, now: now)
  end

  { "the money is let go first" => :itself, "she cancels first" => :reverse }.each do |first, order|
    test "Ann cancels a lesson as the money for part of it is let go, #{first}: it is an hour of credit, once" do
      longer_than_paid
      acts = [ -> { Payments::ReleaseHold.new(CardPayment.find(early.id), now: now).call }, -> { cancel(ann, "2027-01-14 10:00") } ]
      assert_equal [ :done, :done ], in_the_middle(*acts.public_send(order))
      assert_equal "cancelled", @week.reload.status
      assert_equal [ "credited", [ [ "taken_early", 60, 60 ] ] ], [ early.status, credit ]
      assert_empty LeftOverPayment.all
    end
  end

  # --- the bank takes the money back as it becomes credit ----------------------------------------------------------

  # "Once the lesson is cancelled, the dispute is the credit's" (spec, "Money taken early"). The bank's message had found the
  # money as the lesson's, and waited for the lock: the dispute stayed with it, and Ann had the S$80 and the hour.
  { "Mia" => -> { Lessons::CancelByCoach.new(mia, Lesson.find(@week.id), reason: "other", scope: "this_lesson", now: now).call },
    "Ann" => -> { cancel(ann, "2027-01-14 10:00") } }.each do |who, cancels|
    test "#{who} cancels as Ann's bank takes the money back: the hour of credit goes with it" do
      ask(@ann, "2027-01-14 10:00")
      accept(@ann, "2027-01-14 10:00")
      travel_to t("2027-01-09 09:00")
      @week = Lesson.find_by!(payer: @ann, starts_at: t("2027-01-14 10:00"))
      intent = open_screen(@week)
      hear(intent)
      @bank.dispute_becomes("dst_ann", intent_id: intent, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
      told = in_the_middle(-> { instance_exec(&cancels) }, -> { Payments::Chargeback.new("dst_ann", now: now).call })
      assert_equal [ :done, :done ], told
      assert_equal [ "credited", [ [ "taken_early", 60, 0 ] ] ], [ early.status, credit ]
      assert_equal [ [ 8000, 60 ] ], CardDispute.pluck(:amount_cents, :credit_minutes)

      @bank.dispute_becomes("dst_ann", intent_id: intent, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
      Payments::Chargeback.new("dst_ann", now: now).call
      assert_equal [ [ "taken_early", 60, 60 ] ], credit, "HiCoach won: she has the hour again"
    end
  end
end
