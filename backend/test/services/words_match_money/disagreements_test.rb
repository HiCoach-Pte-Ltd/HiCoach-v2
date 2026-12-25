require "test_helper"
require "support/words_match_money"

# What staff read on each decision before they pick it, and what both sides read after, against the money and credit
# the decision moves: every decision, for every way the lesson was paid.
class DisagreementsWordsMatchMoneyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include WordsMatchMoney

  NOON = "2026-12-17 12:00".freeze

  { "all of the lesson goes back" => "refunded-60", "half of it goes back" => "refunded-30" }.each do |what, choice|
    [ 0, 20 ].each do |given_back|
      test "#{what}#{", when Daniel gave back #{given_back} min before" if given_back.positive?}: the words match" do
        checked = each_way_to_pay do
          settle(@lesson.ends_at)
          Waivers::Set.new(coach, lesson, minutes: given_back, now: t(NOON)).call if given_back.positive? && !Cancellations::Rules.free?(lesson)
          label, lines = decide(choice, side: "student") || next
          went_back = { cents: CardRefund.sum(:amount_cents), minutes: CreditBatch.where(lesson_id: @lesson.id).sum(:minutes) }
          assert_equal [ went_back ] * 3, [ label, *lines ].map { figures(_1) }, label
          assert_equal -went_back[:cents], CoachEarning.where(lesson_id: @lesson.id, source: "refund").sum(:amount_cents)
          label
        end
        assert_equal PAID.keys - [ "a code for the whole price", "free", "paid in the old app" ], checked,
                     "the decision is offered for each lesson that was paid for in HiCoach"
      end
    end
  end

  test "charged after all: the sum is what the credit and the card then pay" do
    checked = each_way_to_pay do
      travel_to(t("2026-12-17 10:30")) do
        NoShows::Report.new(sarah, lesson, now: Time.current).call
        NoShows::Answer.new(lesson, agree: true, now: Time.current, by: nil).call
      end
      settle(@lesson.ends_at)
      label, = decide("charged", side: "coach") || next
      payment = Lessons::Payment.new(lesson, now: t(NOON))
      by_credit = Lesson.price_cents_for(@lesson.rate_cents, CreditUse.where(lesson_id: @lesson.id, status: "used").sum(:minutes))
      by_card = CardPayment.where(lesson_id: @lesson.id).sum(:charged_cents)
      # The lowest card payment is more than its part of the price.
      by_card = payment.lesson.rate_cents - by_credit if payment.raised?
      assert_equal figures(label)[:cents], by_credit + by_card, label
      label
    end
    assert_equal PAID.keys - [ "free" ], checked
  end

  private

  # Books the lesson each way (PAID), runs the block and undoes it. The ways the block answered for.
  def each_way_to_pay
    PAID.keys.select do |paid|
      done = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        with_payments do
          book(**PAID[paid])
          done = yield
        end
        raise ActiveRecord::Rollback
      end
      @sarah = nil
      done
    end
  end

  # What the decision's label said, and the line each side reads once it is made; nil when it isn't offered.
  def decide(choice, side:)
    travel_to(t(NOON)) do
      writer = side == "coach" ? coach.user : sarah
      disagreement = Disagreements::Write.new(lesson, user: writer, side: side, text: "That isn't what happened.", now: t(NOON)).call
      label = Disagreements::Decide.choices(disagreement.reload, now: t(NOON)).to_h(&:reverse)[choice] or next
      Disagreements::Decide.new(disagreement, choice: choice, decision: "Decided.", by: staff, now: t(NOON)).call
      CardRefundsJob.perform_now
      CardChargesJob.perform_now
      [ label, [ [ "student", sarah ], [ "coach", coach.user ] ].map { |of, viewer| Disagreements::Page.new(lesson, side: of, viewer: viewer, now: t(NOON)).line } ]
    end
  end

  def staff
    User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |user|
      StaffMember.create!(email: user.email, user: user, approves_payouts: true)
    end
  end

  # The sums a sentence names. Credit given back before and now taken back is not part of what goes back.
  def figures(line)
    said = line.sub(/HiCoach takes back .*? for this lesson earlier\./, "").sub(/Give back [^:]*:/, "")
    { cents: said[/S\$([\d.,]*\d)/, 1].to_r.*(100).to_i,
      minutes: [ minutes(said[/((?:\d+ h )?(?:\d+ min )?)of credit/, 1].to_s), refunded_minutes(said) ].max }
  end
end
