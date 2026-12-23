require "test_helper"
require "support/at_once"

# A disagreement sent in the last second it can be, and saved after it (spec, "Weather reports, coach no-show and
# contests": until 48 hours after the lesson ends). Ann's lesson with Mia, Thu 7 Jan, 10:00 to 11:00 am, S$80, which
# brings Mia S$76.12: it can be withdrawn from Sat 9 Jan, 11:00 am.
module Disagreements
  class LastSecondTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper
    include AtOnce

    TOO_LATE = "That can't be sent now: it was sent already, or the 48 hours after the lesson are over.".freeze

    setup do
      ask(@ann, "2027-01-07 10:00")
      accept(@ann, "2027-01-07 10:00")
      CardHoldsJob.perform_now
    end

    teardown { MediaStore.current = MediaStore::Fake.new }

    def taught
      travel_to t("2027-01-07 11:01")
      CardChargesJob.perform_now
      assert_equal 7612, CoachEarning.where(lesson: anns).sum(:amount_cents)
    end

    def disagree(sent:, file_ids: [])
      Write.new(anns, user: ann, side: "student", text: "It was half an hour.", file_ids: file_ids, now: sent).call
    end

    # Which of them went through, and what the other was told, whoever answered first.
    def told(*acts) = at_once(*acts).sort_by { _1 == :done ? 0 : 1 }

    def withdraw = Coach::Withdraw.new(mia, now: now).call
    def withdrawn = Withdrawal.where(coach_profile: @mia).pluck(:amount_cents)
    def available = Coach::Wallet.available_cents(mia, now)

    test "sent at 10:59:58 and saved after Mia withdrew her S$76.12 at 11:00: it is too late, and the money is hers" do
      taught
      travel_to t("2027-01-09 11:00")
      assert_equal [ :done, TOO_LATE ], told(-> { withdraw }, -> { disagree(sent: now - 2) })
      assert_equal [ [ 7612 ], 0, 0 ], [ withdrawn, available, Disagreement.count ]
    end

    test "saved in the last second: the S$76.12 waits, and Mia can't withdraw it" do
      taught
      travel_to t("2027-01-09 10:59:59")
      nothing = Copy.refusal("nothing_to_withdraw")
      assert_equal [ :done, nothing ], told(-> { disagree(sent: now) }, -> { Coach::Withdraw.new(mia, now: now + 1).call })
      assert_equal [ [], 0, 1 ], [ withdrawn, available, Disagreement.undecided.count ]
    end

    test "saved after Mia closed her account: it is too late, and nothing can come off the closed account" do
      taught
      travel_to t("2027-01-09 11:00")
      close = -> { Identity::CloseAccount.new(User.find(@mia.user_id), now: now).close!("CLOSE") }
      assert_equal [ :done, TOO_LATE ], told(close, -> { disagree(sent: now - 2) })
      assert_equal [ true, 0 ], [ Identity::Access.closed?(User.find(@mia.user_id)), Disagreement.count ]
      assert_equal 7612, CoachEarning.where(coach_profile: @mia).sum(:amount_cents)
    end

    test "the photos take it past 11:00: it is too late, and they aren't sent" do
      taught
      travel_to t("2027-01-09 10:59:58")
      MediaStore.current = store = MediaStore::Fake.new
      id = Files.new(anns, user: ann, side: "student", now: now).start!(name: "court.jpg", content_type: "image/jpeg", byte_size: 2_000)[:id]
      store.put(DisagreementFile.find(id).key, byte_size: 2_000, content_type: "image/jpeg")
      test = self
      store.define_singleton_method(:info) do |key|
        test.travel_to test.t("2027-01-09 11:00:01")
        test.withdraw
        super(key)
      end
      assert_equal TOO_LATE, assert_raises(Requests::Refused) { disagree(sent: now, file_ids: [ id ]) }.message
      assert_equal [ [ 7612 ], 0, nil ], [ withdrawn, Disagreement.count, DisagreementFile.find(id).attached_at ]
    end

    # Both sent as the lesson ends. A report that waited then would cancel the lesson free at midnight, after HiCoach
    # had told both that it stays.
    { "a no-show" => [ -> { NoShows::Report.new(ann, anns, now: now - 1).call }, "no_show_not_reportable" ],
      "the weather" => [ -> { Weather::StudentReport.new(ann, anns, stopped_at: t("2027-01-07 10:30"), now: now - 1).call }, "student_not_reportable" ] }
      .each do |what, (report, refusal)|
      test "Ann's report of #{what}, saved after Mia disagreed as the lesson ended, is refused, and the lesson that stays is charged S$80" do
        travel_to t("2027-01-07 11:00")
        mias = -> { Write.new(anns, user: mia.user, side: "coach", text: "Ann left at 10:20.", now: now).call }
        assert_equal [ :done, Copy.refusal(refusal) ], told(mias, -> { instance_exec(&report) })
        assert_equal 0, NoShowReport.count + StudentWeatherReport.count

        Decide.new(anns.disagreement, choice: "unchanged", decision: "The chat shows it.", by: staff, now: now).call
        said = "HiCoach looked into it and the lesson stays as it is."
        assert_equal [ said ] * 2, [ [ "student", ann ], [ "coach", mia.user ] ].map { |side, viewer| Page.new(anns, side: side, viewer: viewer, now: now).line }
        travel_to t("2027-01-08 00:01")
        [ LapseRequestsJob, CardChargesJob ].each(&:perform_now)
        assert_equal [ "completed", [ 8000 ], 7612 ],
                     [ anns.status, @bank.captured.map(&:last), CoachEarning.where(lesson: anns).sum(:amount_cents) ]
      end
    end
  end
end
