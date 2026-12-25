require "test_helper"

# Staff decide that all or part of a lesson goes back, while credit given back for it before is with another lesson. That
# part comes off the decision, so it stays the student's: also once the other lesson is cancelled and it comes free.
module Credits
  class KeptAfterADecisionTest < ActiveJob::TestCase
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def left(payer = sarah) = Credits.balance(payer_id: payer.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current).minutes

    def staff
      @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |user|
        StaffMember.create!(email: user.email, user: user, approves_payouts: true)
      end
    end

    def decide(lesson, minutes, by:)
      log = Disagreements::Write.new(lesson.reload, user: by, side: "student", text: "It was half the time.", now: Time.current).call
      Disagreements::Decide.new(log, choice: "refunded-#{minutes}", decision: "The photos show it.", by: staff, now: Time.current).call
    end

    def count_again(lesson) = Settle.new(Lesson.find(lesson.id), now: Time.current).call

    # A lesson of 1 h on Tue 15 Dec, paid with credit. Daniel gave some of it back.
    def taught_with_credit_back(minutes)
      travel_to t("2026-12-12 08:45")
      give_card(sarah)
      give_credit(sarah, 60)
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
      Waivers::Set.new(daniel, lesson.reload, minutes: minutes, now: Time.current).call
      lesson
    end

    def book(minutes)
      from = t("2026-12-22 10:00")
      create_confirmed(learner: :sarah_koh, starts_at: from, ends_at: from + minutes.minutes)
    end

    def cancel(lesson) = Lessons::CancelByStudent.new(sarah, Lesson.find(lesson.id), scope: "this_lesson", now: Time.current).call

    test "all of it goes back while 30 min are booked with: the other 30 come, and both stay once the booking is cancelled" do
      with_payments do
        lesson = taught_with_credit_back(30)
        other = book(30)
        decide(lesson, 60, by: sarah)
        assert_equal 30, left

        cancel(other)
        assert_equal 60, left
        2.times { count_again(lesson) }
        assert_equal 60, left
        assert_equal 30, other.credit_uses.sole.minutes, "what the cancelled lesson had"
      end
    end

    test "part of what was given is booked with: the rest is taken back once, and what was booked with stays" do
      with_payments do
        lesson = taught_with_credit_back(45)
        other = book(30)
        decide(lesson, 45, by: sarah)
        assert_equal 15, left

        cancel(other)
        count_again(lesson)
        assert_equal 45, left
      end
    end

    test "nobody has booked with what was given: it is taken back, and the decision's credit alone is left" do
      with_payments do
        lesson = taught_with_credit_back(30)
        decide(lesson, 60, by: sarah)
        2.times { count_again(lesson) }
        assert_equal [ [ "decision", 60 ] ], CreditBatch.where(lesson: lesson).pluck(:source, :minutes)
        assert_equal 60, left
      end
    end
  end
end
