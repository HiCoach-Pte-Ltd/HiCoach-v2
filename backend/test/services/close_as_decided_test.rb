require "test_helper"
require "support/at_once"

# Ann closes her account in the moment staff decide the disagreement about her lesson, three days after it. The
# closing reads what is outstanding one thing at a time: the decision is saved after it read her credit and her
# lessons, and before it reads the disagreements.
class CloseAsDecidedTest < ActiveSupport::TestCase
  include AtOnce

  def closes_as(choice)
    closing = Identity::CloseAccount.new(ann, now: now)
    decide = -> { Disagreements::Decide.new(Disagreement.sole, choice: choice, decision: "Both of you wrote.", by: staff, now: now).call }
    reads = Student::CloseAccount.instance_method(:deciding)
    test = self
    Student::CloseAccount.define_method(:deciding) do
      decide_now, decide = decide, nil
      test.on_its_own_connection(&decide_now).join(15) if decide_now
      reads.bind_call(self)
    end
    closing.close!("CLOSE")
    :closed
  rescue Requests::Refused => e
    e.message
  ensure
    Student::CloseAccount.define_method(:deciding, reads)
    Student::CloseAccount.send(:private, :deciding)
  end

  def refused = "Something is still outstanding, so your account can't be closed yet."

  def lesson_with_credit
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, minutes: 60, source: "package", added_at: now, expires_on: Date.new(2027, 12, 1))
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:05")
    CardChargesJob.perform_now
    Disagreements::Write.new(anns, user: ann, side: "student", text: "We played for 20 minutes.", now: now).call
  end

  def lesson_mia_missed
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 10:30")
    NoShows::Report.new(ann, anns, now: now).call
    NoShows::Answer.new(anns, agree: true, now: now, by: mia.user).call
    travel_to t("2027-01-07 11:05")
    Disagreements::Write.new(anns, user: mia.user, side: "coach", text: "I was on court 3.", now: now).call
  end

  test "an hour of credit comes back to her: the account stays open, so she can use it" do
    lesson_with_credit
    travel_to t("2027-01-10 12:00")
    told = closes_as("refunded-60")
    assert_equal refused, told
  end

  test "her lesson is charged after all: the account stays open until it is" do
    lesson_mia_missed
    travel_to t("2027-01-10 12:00")
    told = closes_as("charged")
    assert_equal refused, told
  end
end
