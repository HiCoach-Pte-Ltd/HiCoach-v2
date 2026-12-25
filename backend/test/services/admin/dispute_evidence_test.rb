require "test_helper"

# What HiCoach can say about a disputed package payment (spec, "Chargebacks"): what became of the package's
# credit, and the lessons that hold or used it. Sarah Koh bought Daniel's 10 hours of tennis for S$955 on Tue
# 1 Dec 2026; its credit lasts 52 weeks, to Tue 30 Nov 2027. By Sat 12 Dec one lesson was taught, one was
# cancelled late and one was cancelled for weather (3 h used), a lesson of 1 h 30 min is booked for Tue 15 Dec,
# and a lesson she cancelled in time gave its credit back: 5 h 30 min is not used. The package is the same to
# the student however its coach is paid, so each case runs "Paid upfront" and "Paid per lesson".
module Admin
  class DisputeEvidenceTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)

    setup do
      @fake = Payments::Fake.new
      Payments.gateway = @fake
    end
    teardown { Payments.gateway = nil }

    def buy(payout)
      travel_to t("2026-12-01 10:00")
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: payout)
      run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
      intent_id = run.start[:intent_id]
      @fake.approve(intent_id)
      @purchase = run.finish(intent_id)
      @taught, @late, @rained, @in_time = %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].map { book("#{_1} 13:00") }
      @booked = book("2026-12-15 10:00", minutes: 90)
      travel_to @taught.ends_at
      @taught.update!(status: "completed")
      cancel(@late, "student", inside_window: true, at: "2026-12-03 09:00")
      cancel(@in_time, "student", inside_window: false, at: "2026-12-03 10:00")
      cancel(@rained, "weather", inside_window: true, at: "2026-12-04 12:00")
    end

    def book(from, minutes: 60) = create_confirmed(learner: :sarah_koh, starts_at: t(from), ends_at: t(from) + minutes.minutes)

    def cancel(lesson, reason, inside_window:, at:)
      travel_to t(at)
      Cancellation.create!(lesson: lesson, reason: reason, inside_window: inside_window, cancelled_at: Time.current)
      lesson.update!(status: "cancelled")
    end

    # What Airwallex says about the dispute now, then its message arriving.
    def bank_says(stage, status, at: now)
      travel_to at
      @fake.dispute_becomes("dst_1", intent_id: @purchase.intent_id, stage: stage, status: status, amount_cents: 95_500)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end

    def evidence(dispute) = DisputeEvidence.new(dispute.reload, now: Time.current)
    def credit(dispute) = evidence(dispute).credit.map { [ _1.label, _1.value ] }
    def lessons(dispute) = evidence(dispute).lessons.map { [ _1.lesson, _1.minutes, _1.outcome ] }

    BOUGHT = [ [ "Credit bought", "10 h" ], [ "Last day to book with it", "30 Nov 2027" ] ].freeze

    %w[upfront per_lesson].each do |payout|
      test "#{payout}: the credit used, held and not used, and each lesson with what became of it" do
        buy(payout)
        dispute = bank_says("RFI", "REQUIRES_RESPONSE")

        assert_equal BOUGHT + [ [ "Used by lessons", "3 h" ], [ "Held by booked lessons", "1 h 30 min" ], [ "Unused, free to book", "5 h 30 min" ] ],
                     credit(dispute)
        assert_equal [ [ @taught, 60, "Taught" ], [ @late, 60, "Cancelled late" ],
                       [ @rained, 60, "Cancelled for weather; 1 h of credit given back" ], [ @booked, 90, "Booked" ] ], lessons(dispute)
        assert_equal [ sarah, daniel.user, "package" ], evidence(dispute).then { [ _1.payer, _1.coach, _1.what ] }
      end

      test "#{payout}: while the bank has the payment the unused credit reads as taken, and as not used again once the dispute is won" do
        buy(payout)
        dispute = bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
        assert_equal BOUGHT + [ [ "Used by lessons", "3 h" ], [ "Held by booked lessons", "1 h 30 min" ], [ "Unused, free to book", "0 min" ],
                                [ "Unused, taken while the bank has the payment", "5 h 30 min" ] ], credit(dispute)

        # The booked lesson keeps its credit and is taught.
        travel_to @booked.ends_at
        @booked.update!(status: "completed")
        assert_equal [ [ "Used by lessons", "4 h 30 min" ], [ "Held by booked lessons", "0 min" ] ], credit(dispute)[2, 2]
        assert_equal [ @booked, 90, "Taught" ], lessons(dispute).last

        bank_says("CHARGEBACK", "WON", at: t("2026-12-20 09:00"))
        assert_equal [ [ "Unused, free to book", "5 h 30 min" ] ], credit(dispute)[4..]
      end

      test "#{payout}: credit past its last day reads as expired, and a dispute takes none of it" do
        buy(payout)
        travel_to @booked.ends_at
        @booked.update!(status: "completed")
        travel_to t("2027-12-01 01:00")
        Packages::Earn.expired(now: Time.current)

        dispute = bank_says("CHARGEBACK", "REQUIRES_RESPONSE", at: t("2027-12-01 09:00"))
        assert_equal BOUGHT + [ [ "Used by lessons", "4 h 30 min" ], [ "Held by booked lessons", "0 min" ], [ "Unused, past its last day", "5 h 30 min" ] ],
                     credit(dispute)
      end

      test "#{payout}: credit paid back to the card when the coach was removed is said apart from what a dispute takes" do
        buy(payout)
        # Removing Daniel cancels the booked lesson free, so its 1 h 30 min is paid back with the 5 h 30 min.
        travel_to t("2026-12-10 09:00")
        StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
        CoachRemovals.remove(daniel, reason: "Stopped answering students", by: users(:nina), now: Time.current)

        dispute = bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
        assert_equal BOUGHT + [ [ "Used by lessons", "3 h" ], [ "Held by booked lessons", "0 min" ], [ "Unused, free to book", "0 min" ],
                                [ "Unused, paid back to the card", "7 h" ] ], credit(dispute)
        assert_equal [ @taught, @late, @rained ], lessons(dispute).map(&:first)
      end
    end

    test "a package's lesson for somebody who isn't the payer or their child names no student" do
      buy("upfront")
      dispute = bank_says("RFI", "REQUIRES_RESPONSE")
      @late.update!(learner: learners(:chloe))
      @rained.update!(learner: learners(:james_wong))
      GuardianLink.create!(parent: sarah, learner: learners(:chloe))
      page = evidence(dispute)
      assert_equal [ "Sarah Koh", "Chloe", "Another student" ], [ @taught, @late, @rained ].map { page.student_of(_1.reload) }
    end

    test "a coach's record that the student didn't show up is said beside its lesson" do
      buy("upfront")
      StudentNoShows.record(@taught, now: t("2026-12-02 13:20"))
      assert_equal "Taught; the coach recorded that the student didn't show up", lessons(bank_says("RFI", "REQUIRES_RESPONSE")).first.last
    end

    test "a student's report that the coach didn't show up is said beside its lesson, and a booking Daniel hasn't answered reads as waiting" do
      buy("upfront")
      NoShowReport.create!(lesson: @taught, reported_by: sarah, reported_at: t("2026-12-02 13:20"), status: "declined",
                           answered_at: t("2026-12-02 13:30"), answered_by: daniel.user)
      travel_to t("2026-12-11 09:00")
      asked = create_request(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))

      rows = lessons(bank_says("RFI", "REQUIRES_RESPONSE"))
      assert_equal "Taught; the student reported that the coach didn't show up, and the coach said no", rows.first.last
      assert_equal [ asked, 60, "Waiting for coach" ], rows.last
    end
  end
end
