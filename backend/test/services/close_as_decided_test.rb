require "test_helper"
require "support/at_once"

# Ann closes her account in the moment something gives her credit or makes a charge: staff decide a disagreement, Mia
# gives credit back, or Mia answers a report that she didn't show up. The closing holds Mia's lock while it reads what
# is outstanding, so either it sees all of it, or it was first.
class CloseAsDecidedTest < ActiveSupport::TestCase
  include AtOnce

  REFUSED = "Something is still outstanding, so your account can't be closed yet.".freeze

  def close = Identity::CloseAccount.new(ann, now: now).close!("CLOSE")
  def close_unused = @closed = Identity::CloseAccount.new(ann, now: now).close_inactive!
  def decide(choice) = Disagreements::Decide.new(Disagreement.sole, choice: choice, decision: "Both of you wrote.", by: staff, now: now).call
  def give_credit = Waivers::Set.new(mia, anns, minutes: 60, now: now).call
  def credit_left = CreditBatch.where(payer: @ann).sum(&:left_minutes)
  def closed? = ann.closed_at.present?

  def booked
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
  end

  def paid_with_credit
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, minutes: 60, source: "package", added_at: now, expires_on: Date.new(2027, 12, 1))
    booked
    travel_to t("2027-01-07 11:05")
    CardChargesJob.perform_now
  end

  # HiCoach decides about it on the third day after.
  def a_credit_lesson_to_decide
    paid_with_credit
    Disagreements::Write.new(anns, user: ann, side: "student", text: "We played for 20 minutes.", now: now).call
    travel_to t("2027-01-10 12:00")
  end

  def reported_missed
    booked
    travel_to t("2027-01-07 10:30")
    NoShows::Report.new(ann, anns, now: now).call
  end

  def a_missed_lesson_to_decide
    reported_missed
    NoShows::Answer.new(anns, agree: true, now: now, by: mia.user).call
    travel_to t("2027-01-07 11:05")
    Disagreements::Write.new(anns, user: mia.user, side: "coach", text: "I was on court 3.", now: now).call
    travel_to t("2027-01-10 12:00")
  end

  # The closing has read her credit and her lessons, and not yet the disagreements, when the other thing happens: all of
  # it, or as far as it gets before it waits for Mia's lock.
  # Returns what the closing said.
  def in_the_middle_of_closing(act, closing: method(:close))
    @answers = Queue.new
    reads, other, test = Student::CloseAccount.instance_method(:deciding), nil, self
    Student::CloseAccount.define_method(:deciding) do
      other ||= test.side(&act).tap { |it| test.wait_until("the other is done, or waits") { !it.alive? || test.waiting_for_a_coach == 1 } }
      reads.bind_call(self)
    end
    said = begin
      closing.call
    rescue Requests::Refused => e
      e.message
    end
    assert_equal [ :done ], answers(other)
    said
  ensure
    Student::CloseAccount.define_method(:deciding, reads)
    Student::CloseAccount.send(:private, :deciding)
  end

  test "an hour of credit comes back to her in the middle of it: the account stays open, so she can use it" do
    a_credit_lesson_to_decide
    assert_equal REFUSED, in_the_middle_of_closing(-> { decide("refunded-60") })
    assert_equal [ false, 60 ], [ closed?, credit_left ]
  end

  test "her lesson is charged after all in the middle of it: the account stays open until it is" do
    a_missed_lesson_to_decide
    assert_equal REFUSED, in_the_middle_of_closing(-> { decide("charged") })
    assert_not closed?
    assert_books "2027-01-10 13:00"
    assert_equal "charged", anns.card_payments.sole.status
  end

  test "Mia gives an hour of credit back first: the account stays open, so she can use it" do
    paid_with_credit
    travel_to t("2027-01-10 12:00")
    assert_equal [ :done, REFUSED ].to_set, at_once(-> { give_credit }, -> { close }).to_set
    assert_equal [ false, 60 ], [ closed?, credit_left ]
  end

  # The rule for credit that reaches somebody after they closed: staff are told, and settle it by hand.
  test "she closes first: Mia's hour of credit reaches a closed account, and staff are told" do
    paid_with_credit
    travel_to t("2027-01-10 12:00")
    assert_equal [ :done, :done ], at_once(-> { close }, -> { give_credit })
    assert_equal [ true, 60 ], [ closed?, credit_left ]
    assert_equal [ ann ], Student::CloseAccount.for_staff(now: now).map(&:user)
  end

  # Whoever is first, the 48 hours to disagree about a lesson keep the account open.
  { "Mia agrees first" => :itself, "she closes first" => :reverse }.each do |first, order|
    test "#{first} as Mia agrees that she didn't show up: the account stays open, and nothing is charged" do
      reported_missed
      travel_to t("2027-01-07 11:05")
      answers = at_once(*[ -> { NoShows::Answer.new(anns, agree: true, now: now, by: mia.user).call }, -> { close } ].public_send(order))
      assert_equal [ :done, REFUSED ].to_set, answers.to_set
      assert_not closed?
      assert_books "2027-01-07 12:00"
      assert_empty anns.card_payments.where(status: "charged")
    end
  end

  # An account nobody has signed in to for 3 years, whose 30 days are over (Identity::Inactive).
  { "HiCoach decides first" => :itself, "the closing is first" => :reverse }.each do |first, order|
    test "#{first} as an unused account is closed for her: it stays open, with her hour of credit" do
      a_credit_lesson_to_decide
      ann.update_columns(last_seen_at: now - 4.years, inactive_told_at: now - 30.days)
      assert_equal [ :done, :done ], at_once(*[ -> { decide("refunded-60") }, -> { close_unused } ].public_send(order))
      assert_equal [ false, false, 60 ], [ @closed, closed?, credit_left ]
    end
  end

  test "HiCoach decides in the middle of closing an unused account for her: it stays open, with her hour of credit" do
    a_credit_lesson_to_decide
    ann.update_columns(last_seen_at: now - 4.years, inactive_told_at: now - 30.days)
    assert_equal false, in_the_middle_of_closing(-> { decide("refunded-60") }, closing: method(:close_unused))
    assert_equal [ false, 60 ], [ closed?, credit_left ]
  end
end
