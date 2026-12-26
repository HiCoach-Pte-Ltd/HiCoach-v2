require "test_helper"
require "support/words_match_money"
require "support/books_agree"
require_relative "../admin/admin_test_helper"
require "support/no_fee_below_zero"

# Money that goes back or is argued about, told as one story each, from Sarah's S$80 lesson with Daniel on Thu 17 Dec
# 2026 or the S$955 package she bought. At every step the coach app, the student app and the admin panel are read, and
# the coach's wallet, Home, monthly graph, Earnings, yearly statement and its file, the money from each student and
# staff's page of the coach agree to the cent (BooksAgree). At the end HiCoach keeps its fee, or the test says what else.
class MoneyGoesBackStoryTest < ActionDispatch::IntegrationTest
  include IdsChecked
  include NoFeeBelowZero
  include ActiveJob::TestHelper
  include AdminTestHelper
  include WordsMatchMoney
  include BooksAgree

  PRICE = 8000
  # Airwallex's stages and statuses.
  TAKEN = %w[CHARGEBACK REQUIRES_RESPONSE].freeze
  WON = %w[CHARGEBACK WON].freeze
  LOST = %w[CHARGEBACK LOST].freeze

  setup do
    empty_books
    users(:sarah_koh).update!(password: "correct-horse")
  end

  # --- A disagreement, decided each way ---

  test "a disagreement: the lesson stays as it is" do
    story do
      taught
      disagreement = disagree
      assert_equal fee_taken, books_agree(t("2026-12-17 12:30"))["pending_cents"], "nothing moves while HiCoach decides"
      decide(disagreement, "unchanged")
      assert_equal fee_taken, books_agree(t("2026-12-17 13:00"))["pending_cents"]
      assert_equal [ "HiCoach looked into it and the lesson stays as it is." ] * 2, [ coach_lesson, student_lesson ].map { _1.dig("disagreement", "line") }
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "a disagreement: part of the lesson goes back to the card and comes off the wallet" do
    story do
      taught
      decide(disagree, "refunded-30")
      assert_equal fee_taken - 4000, books_agree(t("2026-12-17 13:00"))["pending_cents"]
      assert_equal "HiCoach looked into it. S$40 goes back to your card. The bank can take some days to show it.", student_lesson.dig("disagreement", "line")
      assert_equal "HiCoach looked into it. S$40 goes back to Sarah's card and comes off your wallet.", coach_lesson.dig("disagreement", "line")
      CardRefundsJob.perform_now
      assert_equal 4000, @airwallex.refunds.values.sum { _1[:amount_cents] }
      books_agree(t("2026-12-17 14:00"))
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "a disagreement: the card refuses what goes back, and staff send it again" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      @airwallex.refund_becomes(@airwallex.refunds.keys.sole, "FAILED", failure_reason: "Card closed")
      CardRefundsJob.perform_now
      assert_predicate CardRefund.sole, :failed?
      books_agree(t("2026-12-17 14:00"))
      Payments::SendRefund.again!(CardRefund.sole, by: @staff)
      CardRefundsJob.perform_now
      books_agree(t("2026-12-17 15:00"))
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "a refund the card refuses in December and takes in January: staff read it as given back, and as January's, only then" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      assert_equal "S$80 charged, S$40 being sent back", paid_as_staff_read
      @airwallex.refund_becomes(@airwallex.refunds.keys.sole, "FAILED", failure_reason: "Card closed")
      CardRefundsJob.perform_now
      assert_equal "S$80 charged", paid_as_staff_read
      books_agree(t("2027-01-05 09:00"))
      assert_equal 0, Admin::Students::Page.new(sarah, now: Time.current).spent_cents
      Payments::SendRefund.again!(CardRefund.sole, by: @staff)
      CardRefundsJob.perform_now
      assert_equal "S$80 charged, S$40 being sent back", paid_as_staff_read
      books_agree(t("2027-01-05 10:00"))
      assert_equal(-4000, Admin::Students::Page.new(sarah, now: Time.current).spent_cents)
      @airwallex.refund_becomes(@airwallex.refunds.keys.last, "ACCEPTED")
      CardRefundsJob.perform_now
      assert_equal "S$80 charged, S$40 given back", paid_as_staff_read
      assert_equal "HiCoach looked into it. S$40 went back to your card. The bank can take some days to show it.", student_lesson.dig("disagreement", "line")
      assert_equal "HiCoach looked into it. S$40 went back to Sarah's card and came off your wallet.", coach_lesson.dig("disagreement", "line")
    end
  end

  test "a disagreement: a lesson that wasn't charged is charged after all" do
    story do
      book
      # Sarah reports that Daniel didn't come, he doesn't answer by midnight, so she isn't charged; then he disagrees.
      travel_to(@lesson.starts_at + 20.minutes) { NoShows::Report.new(sarah, lesson, now: Time.current).call }
      travel_to(t("2026-12-18 00:00")) { NoShows::AcceptUnanswered.new(now: Time.current).call }
      disagreement = travel_to(t("2026-12-18 08:00")) { Disagreements::Write.new(lesson, user: users(:daniel), side: "coach", text: "I was there.", now: Time.current).call }
      assert_equal 0, books_agree(t("2026-12-18 09:00"))["pending_cents"]
      decide(disagreement, "charged", at: t("2026-12-18 12:45"))
      assert_match "You're paid once Sarah's payment goes through.", coach_lesson.dig("disagreement", "line")
      CardChargesJob.perform_now
      assert_equal fee_taken, books_agree(t("2026-12-18 14:00"))["pending_cents"]
      assert_equal [ "HiCoach looked into it and decided the lesson went ahead, so it is charged in full." ] * 2,
                   [ coach_lesson, student_lesson ].map { _1.dig("disagreement", "line") }
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "a disagreement about a lesson paid with a package: the hour comes back, and the coach keeps the money for it" do
    story do
      package_used_once("per_lesson")
      before = books_agree(t("2026-12-17 12:30"))["pending_cents"]
      decide(disagree, "refunded-60")
      assert_equal before, books_agree(t("2026-12-17 13:00"))["pending_cents"]
      assert_equal "HiCoach looked into it. 1 credit refunded for booked or new lessons with Daniel.", student_lesson.dig("disagreement", "line")
      assert_equal "HiCoach looked into it. 1 credit refunded to Sarah for booked or new lessons with you. You keep what you were paid for it, " \
                   "so the new lesson pays nothing more.", coach_lesson.dig("disagreement", "line")
      teach_another(t("2026-12-22 10:00"))
      books_agree(t("2026-12-22 12:00"))
      travel_to(t("2027-12-30 09:00")) { Packages::Earn.expired(now: Time.current) }
      books_agree(t("2027-12-30 10:00"))
      purchase = PackagePurchase.last
      assert_equal purchase.charged_cents - purchase.coach_cents, hicoach_keeps(@airwallex), "the coach is paid for 10 hours, not 11"
    end
  end

  # --- A bank dispute ---

  test "a bank dispute of a lesson, won: off the wallet, then back" do
    story do
      taught
      dispute(TAKEN)
      assert_equal [ -PRICE, fee_taken ], books_agree(t("2026-12-17 13:00")).values_at("available_cents", "pending_cents")
      assert_equal "Sarah disputed this payment and the bank took it back. S$80 is off your wallet, and goes back if the dispute is won.", coach_lesson.dig("payment", "note")
      assert_includes notices, coach_lesson.dig("payment", "note")
      assert_equal "S$80 charged to your card, S$80 taken back by the bank", student_payment
      dispute(WON)
      assert_equal [ 0, fee_taken ], books_agree(t("2026-12-18 13:00")).values_at("available_cents", "pending_cents")
      assert_equal "Sarah disputed this payment and the bank gave it back. S$80 is back in your wallet.", coach_lesson.dig("payment", "note")
      assert_equal "S$80 charged to your card", student_payment
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "a bank dispute of a lesson, lost: the coach is told once that it stays off the wallet" do
    story do
      taught
      dispute(TAKEN)
      before = books_agree(t("2026-12-17 13:00"))
      dispute(%w[CHARGEBACK CHALLENGED])
      said = "The dispute of Sarah's payment wasn't won, so the S$80 already off your wallet stays off. It isn't taken again."
      assert_not_includes notices, said
      dispute(LOST)
      assert_equal before.values_at("available_cents", "pending_cents"), books_agree(t("2026-12-18 13:00")).values_at("available_cents", "pending_cents"), "no money moves"
      assert_equal said, notices.last
      # Said again by Airwallex, and lost again after the bank took it further.
      [ LOST, %w[PRE_ARBITRATION PENDING_DECISION], %w[PRE_ARBITRATION LOST] ].each { dispute(_1) }
      assert_equal 1, notices.count(said)
      assert_equal "Sarah disputed this payment and the bank took it back. S$80 is off your wallet.", coach_lesson.dig("payment", "note")
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  # HiCoach bears what the student gets twice, so the coach never gives back more than was charged (Joshua, 23 Dec 2026).
  test "the bank takes S$80 a moment before HiCoach's S$40 is sent: staff don't read that the student has it twice" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(TAKEN)
      assert_equal "S$80 (S$40 of it off the coach's wallet; S$40 that HiCoach gave back isn't sent yet: look here again in 10 minutes)", staff_read_of_dispute("Open disputes")
      get evidence_admin_dispute_path(CardDispute.sole)
      assert_empty css_select("#refunds")
      CardRefundsJob.perform_now
      assert_equal "S$80 (S$40 of it off the coach's wallet; the coach had given back S$40 for a refund that didn't go through: don't send it again)", staff_read_of_dispute("Open disputes")
    end
  end

  test "S$40 refunded, then the bank takes all S$80: the coach gives back S$80 in all, and HiCoach the other S$40" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      dispute(TAKEN)
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
      assert_equal "Sarah disputed this payment and the bank took it back. S$40 is off your wallet, and goes back if the dispute is won.",
                   coach_lesson.dig("payment", "note")
      assert_includes notices, coach_lesson.dig("payment", "note")
      dispute(LOST)
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 15:00"))
      assert_equal "The dispute of Sarah's payment wasn't won, so the S$40 already off your wallet stays off. It isn't taken again.", notices.last
      assert_equal fee - 4000, hicoach_keeps(@airwallex)
      assert_equal [ 0, PRICE - fee_taken, fee_taken - PRICE ], statement(2026).then { [ _1.paid, _1.fee, _1.received ] }

      assert_equal "S$80 (S$40 of it off the coach's wallet; S$40 of this payment was already refunded to the card, so the student gets S$120 back " \
                   "for the S$80 they paid; HiCoach bears S$40)", staff_read_of_dispute
      get evidence_admin_dispute_path(CardDispute.sole)
      assert_equal [ "S$40", "being sent by Airwallex (decided Thu 17 Dec 2026, 12:45 pm), Airwallex's number #{CardRefund.sole.airwallex_id}" ],
                   css_select("#refunds dt, #refunds dd").map { _1.text.squish }
    end
  end

  test "S$40 refunded, then a dispute that is won: only what the dispute took comes back" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(TAKEN)
      dispute(WON)
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
      assert_equal "Sarah disputed this payment and the bank gave it back. S$40 is back in your wallet.", coach_lesson.dig("payment", "note")
      assert_includes notices, coach_lesson.dig("payment", "note")
      CardRefundsJob.perform_now
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "the dispute first, won, then S$40 refunded, then the bank takes it further: S$80 in all again" do
    story do
      taught
      dispute(TAKEN)
      disagreement = disagree
      assert_equal [ "unchanged" ], Disagreements::Decide.choices(disagreement, now: Time.current).map(&:last), "nothing is refunded while the bank has it"
      dispute(WON)
      assert_equal "Sarah disputed this payment and the bank gave it back. S$80 is back in your wallet.", coach_lesson.dig("payment", "note")
      decide(disagreement, "refunded-30")
      assert_equal "S$40 is going back to Sarah's card.", coach_lesson.dig("payment", "note")
      CardRefundsJob.perform_now
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
      dispute(%w[PRE_ARBITRATION PENDING_DECISION])
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 15:00"))
      dispute(%w[PRE_ARBITRATION WON])
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 16:00"))
      assert_equal "Sarah disputed this payment and the bank gave it back. S$40 is back in your wallet.", coach_lesson.dig("payment", "note")
      dispute(%w[ARBITRATION LOST])
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 17:00"))
      assert_equal fee - 4000, hicoach_keeps(@airwallex)
    end
  end

  test "S$40 refunded, then a dispute of part: the coach pays it up to the S$80, and HiCoach only what is over" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      dispute(TAKEN, 3000)
      assert_equal fee_taken - 7000, in_wallet(t("2026-12-17 14:00"))
      assert_equal "S$30 (off the coach's wallet)", staff_read_of_dispute("Open disputes")
      dispute(TAKEN, 5000)
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 15:00"))
      assert_match "S$40 of it off the coach's wallet; S$40 of this payment was already refunded to the card, so the student gets S$90 back " \
                   "for the S$80 they paid; HiCoach bears S$10", staff_read_of_dispute("Open disputes")
      assert_equal fee - 1000, hicoach_keeps(@airwallex)
    end
  end

  test "all of it refunded, then disputed: nothing more comes off the coach, who isn't told of money that doesn't move" do
    story do
      taught
      decide(disagree, "refunded-60")
      CardRefundsJob.perform_now
      told = notices
      dispute(TAKEN)
      dispute(LOST)
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
      assert_equal told, notices
      assert_equal "Sarah disputed this payment and the bank took it back. Nothing more comes off your wallet.", coach_lesson.dig("payment", "note")
      assert_equal "S$80 (nothing more off the coach's wallet; S$80 of this payment was already refunded to the card, so the student gets S$160 back " \
                   "for the S$80 they paid; HiCoach bears S$80)", staff_read_of_dispute
      assert_equal fee - PRICE, hicoach_keeps(@airwallex)
    end
  end

  test "a refund the card refused, then a dispute: the coach had given it back already, and staff read not to send it again" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      @airwallex.refund_becomes(@airwallex.refunds.keys.sole, "FAILED", failure_reason: "Card closed")
      CardRefundsJob.perform_now
      dispute(LOST)
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
      assert_equal "S$80 (S$40 of it off the coach's wallet; the coach had given back S$40 for a refund that didn't go through: don't send it again)", staff_read_of_dispute
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "a refund the card refused, then the bank takes a little more: staff read what is still the student's" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      @airwallex.refund_becomes(@airwallex.refunds.keys.sole, "FAILED", failure_reason: "Card closed")
      CardRefundsJob.perform_now
      dispute(TAKEN, 5000)
      # The coach gave back S$80 and the student got S$50.
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
      note = "S$50 (S$40 of it off the coach's wallet; the coach had given back S$40 for a refund that didn't go through: don't send it again. " \
             "S$30 of it is still the student's, so settle that by hand"
      assert_equal "#{note} once the dispute is over)", staff_read_of_dispute("Open disputes")
      assert_equal "HiCoach looked into it. S$40 couldn't be sent back to your card.", student_lesson.dig("disagreement", "line"), "some is still theirs"
      dispute(LOST, 5000)
      assert_equal "#{note})", staff_read_of_dispute
      assert_equal fee + 3000, hicoach_keeps(@airwallex)
    end
  end

  test "a refund decided and not sent yet when the bank takes the payment: it isn't sent until the dispute is won" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(TAKEN)
      2.times { CardRefundsJob.perform_now }
      assert_empty @airwallex.refunds
      assert_predicate CardRefund.sole, :failed?
      why = "Sarah disputed this payment with the bank, so S$40 can't be sent now: the bank could give it back too. " \
            "Wait until the dispute is over. If it is won or dropped, send it then. If it is lost, this page says what to do."
      assert_equal [ why, false ], staff_read_of_refund
      assert_equal why, assert_raises(Admin::Refused) { Payments::SendRefund.again!(CardRefund.sole, by: @staff) }.message
      assert_equal "S$80 charged to your card, S$80 taken back by the bank", student_payment
      rows = Student::PaymentHistory.new(users(:sarah_koh)).months.flat_map(&:rows).map { [ _1.lines.last, _1.amount ] }
      assert_equal [ "Taken back by your bank", "-S$80" ], rows.first
      assert_not_includes rows.flatten.join, "couldn't be sent back"
      given = "Your bank gave you back the S$80 you paid, so the S$40 isn't sent as well."
      assert_equal "HiCoach looked into it. #{given}", student_lesson.dig("disagreement", "line")
      other = Disagreements::Page.new(Lesson.find(CardRefund.sole.lesson.id), side: "student", viewer: users(:lisa), now: Time.current).line
      assert_equal "HiCoach looked into it. S$40 couldn't be sent back to Sarah's card.", other, "the other parent"
      assert_equal "HiCoach looked into it. Sarah's bank gave back the S$80, so the S$40 isn't sent as well. It is off your wallet already.",
                   coach_lesson.dig("disagreement", "line")
      told = Notification.where(kind: "refund_failed").sole
      assert_equal "Your lesson on Thu 17 Dec, 10:00 am: #{given}", told.body
      books_agree(t("2026-12-17 14:00"))

      dispute(WON)
      assert_equal "HiCoach looked into it. S$40 couldn't be sent back to your card.", student_lesson.dig("disagreement", "line")
      assert_equal [ due("S$40"), true ], staff_read_of_refund
      Payments::SendRefund.again!(CardRefund.sole, by: @staff)
      CardRefundsJob.perform_now
      assert_equal [ 4000 ], @airwallex.refunds.values.map { _1[:amount_cents] }
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 15:00"))
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  [ %w[RFI EXPIRED], %w[PRE_CHARGEBACK EXPIRED], %w[RFI CHALLENGED] ].each do |enquiry|
    test "a refund decided while the bank's enquiry stands at #{enquiry.join(" ")}: it isn't sent, so the bank's S$80 is all Sarah gets" do
      story do
        taught
        decide(disagree, "refunded-30")
        dispute(enquiry)
        CardRefundsJob.perform_now
        assert_empty @airwallex.refunds
        assert_equal [ "Sarah disputed this payment with the bank, so S$40 can't be sent now: the bank could give it back too. Airwallex may never say " \
                       "how this one ends, so ask them. Once they say the bank won't take the money, end the enquiry on the " \
                       "Disputes page. Then you can send it here.", false ], staff_read_of_refund
        assert_equal "HiCoach looked into it. S$40 goes back to your card once the bank has finished looking into this payment.", student_lesson.dig("disagreement", "line")
        get "/admin/disputes"
        assert_select "[aria-label='Open disputes'] tbody tr", 1

        dispute(LOST)
        assert_equal [ "The bank gave Sarah S$80 of this payment back, so the S$40 isn't sent any more.", false ], staff_read_of_refund
        books_agree(t("2026-12-17 14:00"))
      end
    end
  end

  test "staff end an enquiry Airwallex never says the end of: the refund goes, and the bank taking the money after all costs HiCoach that part" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI EXPIRED])
      CardRefundsJob.perform_now
      get "/admin/disputes"
      assert_match(/\AEnd the bank's enquiry about [^?]+'s S\$80\? .* HiCoach can lose it\. It can't be undone\.\z/, css_select("form[action$='end_enquiry']").sole["data-ask"])
      end_it = ->(note) { post css_select("form[action$='end_enquiry']").first["action"], params: { note: note }; follow_redirect! }
      money = -> { [ CoachEarning.sum(:amount_cents), CreditBatch.count, @airwallex.refunds.size ] }
      before = money.call
      end_it.call(" ")
      assert_includes response.body, "Write what Airwallex told you."
      end_it.call("Airwallex, 17 Dec: the bank closed it.")
      assert_select "[aria-label='Disputes that are over'] tbody tr", /Not answered in time.*Ended by hand by #{@staff.name}, Thu 17 Dec 2026, 12:45 pm: Airwallex, 17 Dec: the bank closed it\./m
      assert_select "form[action$='end_enquiry']", count: 0
      assert_equal before, money.call
      # The same message once more changes nothing.
      dispute(%w[RFI EXPIRED])
      assert_empty CardDispute.still_open

      assert_equal [ due("S$40"), true ], staff_read_of_refund
      Payments::SendRefund.again!(CardRefund.sole, by: @staff)
      CardRefundsJob.perform_now
      assert_equal [ 4000 ], @airwallex.refunds.values.map { _1[:amount_cents] }

      dispute(TAKEN)
      get "/admin/disputes"
      assert_select "[aria-label='Open disputes'] tbody tr", /The bank has gone on since\./
      dispute(LOST)
      # Daniel gives back the lesson's S$80 in all, and HiCoach the S$40 Sarah has twice.
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
    end
  end

  # While the bank only asks and has taken nothing, staff can decide (Joshua, M157). Each way it can end: [ what the bank says next,
  # how much it takes, what HiCoach still sends to the card, what staff settle by hand ].
  {
    "the bank drops it" => [ [ %w[RFI REVERSED] ], 0, PRICE, 0 ],
    "the bank takes S$80" => [ [ TAKEN, LOST ], PRICE, 0, 0 ],
    "the bank takes S$30" => [ [ TAKEN, LOST ], 3000, 0, 5000 ],
    "the bank takes S$80 and HiCoach wins it back" => [ [ TAKEN, WON ], PRICE, PRICE, 0 ],
    "it runs out unanswered and staff end it" => [ [ %w[RFI EXPIRED], :end_enquiry ], 0, PRICE, 0 ],
    "it runs out unanswered and the bank takes S$80 after all" => [ [ %w[RFI EXPIRED], TAKEN, LOST ], PRICE, 0, 0 ]
  }.each do |how, (steps, bank_cents, sent, settled)|
    [ %i[ask decide], %i[decide ask] ].product([ true, false ]).each do |order, job_first|
      test "S$80 decided, #{order.first} first, #{'and tried, ' if job_first}then #{how}: Daniel pays S$80 once and Sarah has it once" do
        story do
          taught
          report = disagree
          order.each { _1 == :ask ? dispute(%w[RFI REQUIRES_RESPONSE]) : decide(report, "refunded-60") }
          if job_first
            2.times { CardRefundsJob.perform_now }
            assert_empty @airwallex.refunds
            assert_equal false, staff_read_of_refund.last, "no button while the bank asks"
          end
          assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 13:00"))
          steps.each do |step|
            if step == :end_enquiry then Payments::Chargeback.end_enquiry!(CardDispute.sole, note: "Airwallex: the bank closed it.", by: @staff, now: Time.current)
            else dispute(step, bank_cents.zero? ? PRICE : bank_cents)
            end
            CardRefundsJob.perform_now if job_first
            assert_equal fee_taken - PRICE, in_wallet(Time.current + 1.minute), step
          end
          CardRefundsJob.perform_now
          assert_equal [ due("S$80"), true ], staff_read_of_refund if sent.positive? && CardRefund.sole.failed?
          2.times { Payments::SendRefund.again!(CardRefund.sole, by: @staff) if CardRefund.sole.failed? && Payments::Chargeback.why_no_refund(CardRefund.sole).nil? }
          2.times { CardRefundsJob.perform_now }
          assert_equal sent, @airwallex.refunds.values.sum { _1[:amount_cents] }
          if settled.positive?
            assert_equal "The bank gave Sarah S$30 of this payment back. S$50 of the S$80 is still Sarah's, so settle that by hand.", staff_read_of_refund.first
            travel 30.minutes
            Payments::SendRefund.by_hand!(CardRefund.sole, note: "Paid by PayNow", hicoach_paid_cents: settled, by: @staff, now: Time.current)
          end
          stays_with_bank = steps.last == WON ? 0 : bank_cents
          assert_equal PRICE, stays_with_bank + sent + settled
          assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(Time.current + 1.minute), hicoach_keeps(@airwallex, by_hand: -settled) ]
        end
      end
    end
  end

  test "staff, Sarah and Daniel read that the S$80 waits for the bank, and Sarah is told once" do
    story do
      taught
      report = disagree
      dispute(%w[RFI REQUIRES_RESPONSE])
      get "/admin/disagreements"
      assert_includes response.parsed_body.text.squish, "Sarah's bank is asking about this payment and has taken nothing. What you give back comes off Daniel's wallet now. " \
        "It goes to Sarah's card once the bank has finished: send it from this page then. If the bank gives Sarah the money, it isn't sent as well."
      decide(report, "refunded-60")
      waits = "once the bank has finished looking into this payment."
      2.times do
        assert_equal "HiCoach looked into it. S$80 goes back to your card #{waits}", student_lesson.dig("disagreement", "line")
        assert_equal "HiCoach looked into it. S$80 goes back to Sarah's card #{waits} It is off your wallet already.", coach_lesson.dig("disagreement", "line")
        CardRefundsJob.perform_now
      end
      assert_equal "S$80 charged to your card, S$80 goes back once the bank has finished looking into this payment", student_payment
      # The other parent reads nothing about Sarah's bank (P57).
      about = Lesson.find(CardRefund.sole.lesson.id)
      assert_equal [ "S$80 charged to Sarah's card, S$80 isn't sent back yet", "HiCoach looked into it. S$80 isn't sent to Sarah's card yet." ],
                   [ Student::PaymentLine.new(about, users(:lisa)).call, Disagreements::Page.new(about, side: "student", viewer: users(:lisa), now: Time.current).line ]
      assert_equal "Sarah's bank is asking about this payment. S$80 goes back to Sarah's card once the bank has finished. It is off your wallet already, for Sarah.",
                   coach_lesson.dig("payment", "note")
      history = Student::PaymentHistory.new(sarah).months.to_s
      assert_includes history, "S$80 goes back once the bank has finished looking into this payment"
      assert_match(/S\$80 goes back to your card once the bank/, Notification.find_by!(user: sarah, kind: "lesson_disagreement_decided").body)
      assert_empty Notification.where(kind: %w[refund_failed student_refund_failed])
    end
  end

  test "S$40 decided before the bank asks: Sarah is told once that it waits" do
    story do
      taught
      decide(disagree, "refunded-30")
      travel 1.minute
      dispute(%w[RFI REQUIRES_RESPONSE])
      2.times { CardRefundsJob.perform_now }
      notice = Notification.where(kind: "refund_failed").sole
      assert_equal [ sarah, "Refund waits for your bank" ], [ notice.user, notice.title ]
      assert_match(/S\$40 goes back to your card once the bank has finished looking into this payment\./, notice.body)
    end
  end

  # [ what the bank takes, what HiCoach still sends to the card, what staff settle by hand ]
  { "the bank drops it" => [ 0, 4000, 0 ], "the bank takes S$30" => [ 3000, 0, 1000 ], "the bank takes S$80" => [ PRICE, 0, 0 ] }.each do |how, (bank_cents, sent, settled)|
    test "S$40 went back by hand, the bank asks, staff give all of it back, then #{how}: Daniel pays S$80 once" do
      story do
        taught
        report = disagree
        refund_in_web_app(4000)
        dispute(%w[RFI REQUIRES_RESPONSE])
        travel_to t("2026-12-17 12:45")
        Disagreements::Decide.new(report.reload, choice: "refunded-60", decision: "Decided.", by: @staff, now: Time.current, by_hand_cents: 4000, by_hand_paid_by: "coach").call
        CardRefundsJob.perform_now
        assert_equal [ 4000, "failed" ], CardRefund.sole.values_at(:amount_cents, :status)
        assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 13:00"))
        if bank_cents.zero?
          dispute(%w[RFI REVERSED])
          Payments::SendRefund.again!(CardRefund.sole, by: @staff)
          2.times { CardRefundsJob.perform_now }
        else
          dispute(TAKEN, bank_cents)
          dispute(LOST, bank_cents)
          assert_raises(Admin::Refused) { Payments::SendRefund.again!(CardRefund.sole, by: @staff) }
          travel 30.minutes
          Payments::SendRefund.by_hand!(CardRefund.sole, note: "Checked", hicoach_paid_cents: settled, by: @staff, now: Time.current)
        end
        assert_equal sent, @airwallex.refunds.values.sum { _1[:amount_cents] } - 4000
        # What went back by hand before the bank took all of it is Sarah's twice, and HiCoach bears that.
        twice = 4000 + bank_cents + sent + settled - PRICE
        assert_equal bank_cents == PRICE ? 4000 : 0, twice
        assert_equal [ fee_taken - PRICE, fee - twice ], [ in_wallet(Time.current + 1.minute), hicoach_keeps(@airwallex, by_hand: -settled) ]
      end
    end
  end

  test "HiCoach's own late refund still waits for the bank's question to end" do
    story do
      taught
      travel_to t("2026-12-20 12:00")
      dispute(%w[RFI REQUIRES_RESPONSE])
      assert_match(/disputed this payment with the bank/, Disagreements::LateGiveBack.for(@lesson.reload, now: Time.current).problem)
    end
  end

  test "an enquiry is ended by hand only where Airwallex says it stands without an end, and only by staff who approve payouts" do
    story do
      taught
      dispute(%w[RFI EXPIRED])
      enquiry = CardDispute.sole
      finish = -> { Payments::Chargeback.end_enquiry!(enquiry.reload, note: "Closed", by: @staff, now: Time.current) }
      # Airwallex's message about what came next was lost.
      { TAKEN => "Needs HiCoach's answer", %w[RFI REQUIRES_RESPONSE] => "The bank is asking for information", WON => "Won: the money is back" }.each do |(stage, status), says|
        @airwallex.dispute_becomes("dispute", intent_id: enquiry.card_payment.intent_id, stage: stage, status: status, amount_cents: PRICE)
        assert_equal "This one can't be ended by hand. Airwallex says: #{says}.", assert_raises(Admin::Refused, &finish).message
        assert_equal [ stage, status, nil ], enquiry.reload.values_at(:stage, :status, :ended_at)
      end

      dispute(%w[RFI CHALLENGED])
      @airwallex.stub(:dispute, ->(_) { raise Payments::Unavailable, "down" }) { assert_raises(Payments::Unavailable, &finish) }
      StaffMember.update_all(approves_payouts: false)
      StaffMember.create!(email: "lee@hicoach.app", approves_payouts: true)
      get "/admin/disputes"
      assert_select "[aria-label='Open disputes'] p", "Only staff named to approve payouts can end this enquiry. Ask lee@hicoach.app."
      assert_select "form[action$='end_enquiry']", count: 0
      assert_raises(Admin::Refused, &finish)
      assert_nil enquiry.reload.ended_at
      StaffMember.update_all(approves_payouts: true)
      finish.call
      assert_predicate enquiry.reload, :over?
      get "/admin/disputes"
      assert_select "[aria-label='Disputes that are over'] tbody tr", /Answered\s+Ended by hand by/
    end
  end

  test "an old enquiry of the bank's beside a dispute it won: staff read that the bank gave the money back, and nothing is sent" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI EXPIRED])
      CardRefundsJob.perform_now
      CardDispute.sole.update!(airwallex_id: "dst_old")
      dispute(LOST)
      assert_equal 2, CardDispute.count
      assert_equal [ "The bank gave Sarah S$80 of this payment back, and another enquiry about it is still open, so S$40 can't be sent from here. " \
                     "Ask Airwallex whether the bank can take more, then settle by hand what is still Sarah's.", false ], staff_read_of_refund
      assert_empty @airwallex.refunds
    end
  end

  test "a refund of a payment whose enquiry HiCoach accepted is made at Airwallex: it isn't sent from here too, and staff settle it by hand" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI EXPIRED])
      CardRefundsJob.perform_now
      dispute(%w[RFI ACCEPTED])
      why = "HiCoach accepted the bank's enquiry about this payment at Airwallex, and its refund is made there, so S$40 can't be sent from here: Sarah could " \
            "get it twice. Check in Airwallex's web app that Sarah got it, or refund it there. Then mark it settled by hand."
      assert_equal [ why, false ], staff_read_of_refund
      assert_equal why, assert_raises(Admin::Refused) { Payments::SendRefund.again!(CardRefund.sole, by: @staff) }.message
      # Airwallex never gave us this refund, so it is asked once more, half an hour after it failed.
      travel 30.minutes
      Payments::SendRefund.by_hand!(CardRefund.sole, note: "Refunded S$40 in Airwallex's web app, 17 Dec.", hicoach_paid_cents: CardRefund.sole.amount_cents, by: @staff, now: Time.current)
      assert_empty @airwallex.refunds
      books_agree(t("2026-12-17 14:00"))
    end
  end

  test "S$10 of the S$40 is recorded as refunded for the enquiry HiCoach accepted: staff are told to refund only the S$30 that is still Sarah's" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI ACCEPTED])
      CardRefundsJob.perform_now
      travel 1.hour
      refund_in_web_app(1000)
      assert_equal "S$10 is recorded as refunded for the bank's enquiry.", record_refund
      assert_equal [ "HiCoach accepted the bank's enquiry about this payment at Airwallex, and S$10 is recorded as refunded there, so S$40 can't be sent from here: " \
                     "S$30 of it is still Sarah's. Refund only that at Airwallex, or settle it another way. Then mark it settled by hand.", false ], staff_read_of_refund
      assert_match(/S\$10 went back, S\$30 couldn't be sent back/, student_payment)

      # A second refund that failed: the S$10 is said once for both, so neither says what is still hers.
      payment = CardRefund.sole.card_payment
      payment.card_refunds.create!(amount_cents: 3000, status: "failed")
      payment.reload.card_refunds.each do |refund|
        assert_match(/Check in Airwallex's web app that Sarah got it, or refund it there\. Then mark it settled by hand\.\z/, Payments::Chargeback.why_no_refund(refund))
      end
    end
  end

  { PRICE => "The bank gave Sarah S$80 of this payment back, which is all of it, so the S$40 isn't sent any more.",
    4000 => "The bank gave Sarah S$40 of this payment back, and HiCoach accepted an enquiry about it too, so S$40 can't be sent from here. " \
            "Check in Airwallex's web app what Sarah got, then settle by hand what is still Sarah's." }.each do |cents, why|
    test "an enquiry HiCoach accepted beside a dispute of S$#{cents / 100} the bank won: staff aren't told to refund what Sarah has" do
      story do
        taught
        decide(disagree, "refunded-30")
        dispute(%w[RFI ACCEPTED])
        CardRefundsJob.perform_now
        CardDispute.sole.update!(airwallex_id: "dst_accepted")
        dispute(LOST, cents)
        assert_equal 2, CardDispute.count
        assert_equal [ why, false ], staff_read_of_refund
        assert_equal why, assert_raises(Admin::Refused) { Payments::SendRefund.again!(CardRefund.sole, by: @staff) }.message
        assert_empty @airwallex.refunds
      end
    end
  end

  test "a refund decided after HiCoach accepted the enquiry isn't sent from here either" do
    story do
      taught
      report = disagree
      dispute(%w[RFI ACCEPTED])
      decide(report, "refunded-30")
      CardRefundsJob.perform_now
      assert_empty @airwallex.refunds
      assert_match(/its refund is made there/, staff_read_of_refund.first)
    end
  end

  test "an enquiry HiCoach accepted: staff are told to check the refund at Airwallex, and only the bank's own money is said to be kept" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      assert_equal "Accepted: check at Airwallex that the student was refunded", CardDispute.sole.standing
      assert_equal fee_taken, in_wallet(t("2026-12-17 14:00"))
      dispute(%w[CHARGEBACK ACCEPTED])
      assert_equal "Accepted: the student keeps the money", CardDispute.sole.standing
    end
  end

  # Staff accepted the bank's enquiry in Airwallex's web app and refunded it there. Only Airwallex says how much.
  test "an enquiry HiCoach accepted and refunded: the S$80 comes off the coach once, and not before Airwallex has the refund" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      assert_equal "HiCoach finds no refund of this payment at Airwallex since the enquiry came, so nothing is recorded. Look in Airwallex's web app. " \
                   "If the refund is there, don't make it again: tell Joshua. If it isn't, make it there and press \"Record the refund\" again.", record_refund
      refund = refund_in_web_app(PRICE, state: "RECEIVED")
      assert_equal "Airwallex is still sending this refund. Try again once Airwallex shows it as accepted.", record_refund
      @airwallex.refund_becomes(refund, "FAILED")
      assert_match(/finds no refund/, record_refund)
      refund_in_web_app(PRICE)
      @airwallex.down = true
      assert_equal "Airwallex can't be reached just now, so nothing is recorded. Try again in a few minutes.", record_refund
      @airwallex.down = false
      assert_equal fee_taken, in_wallet(t("2026-12-17 13:00"))
      assert_empty notices

      assert_equal "S$80 is recorded as refunded for the bank's enquiry.", record_refund
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
      lost = "Sarah disputed this payment, so HiCoach gave money back. S$80 is off your wallet."
      assert_equal [ lost, [ lost ] ], [ coach_lesson.dig("payment", "note"), notices ]
      assert_equal "S$80 charged to your card, S$80 went back", student_payment
      assert_equal "S$80 (off the coach's wallet)", staff_read_of_dispute
      assert_equal "Accepted: S$80 was refunded at Airwallex", CardDispute.sole.standing

      # Pressed again by someone whose page is old, and Airwallex's message once more.
      get "/admin/disputes"
      assert_select "[aria-label='Disputes that are over'] td", / recorded as refunded at Airwallex by #{@staff.name}, Thu 17 Dec 2026/
      assert_select "a[href$='/refunds']", count: 0
      assert_equal "There is no refund to record for this one.", record_refund
      dispute(%w[RFI ACCEPTED])
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 15:00"))
      assert_equal [ 1, fee ], [ notices.size, hicoach_keeps(@airwallex) ]
    end
  end

  test "an enquiry HiCoach accepted and refunded in part: that part comes off the coach once, and the rest when it is refunded too" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(4000)
      record_refund
      assert_equal "S$40 is recorded already, and HiCoach finds no other refund of this payment at Airwallex.", record_refund
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
      assert_equal [ "S$80 charged to your card, S$40 went back", "S$80 (S$40 of it off the coach's wallet)" ], [ student_payment, staff_read_of_dispute ]
      refund_in_web_app(4000)
      get "/admin/disputes/#{CardDispute.sole.id}/refunds"
      assert_select ".admin-hint", /S\$40 is recorded already\./
      assert_match(/\ARecord what you ticked as refunded to [^?]+ for the bank's enquiry about S\$80\? What comes off [^.]+'s wallet is on this page\. It can't be undone\.\z/,
                   css_select("form[action$='record_refund']").sole["data-ask"])
      record_refund
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 15:00"))
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  { PRICE => PRICE, 4000 => 4000 }.each do |refunded, stays_off|
    test "S$#{refunded / 100} refunded for an enquiry, then the bank takes the S$80 after all: the coach gives back S$80 in all, and HiCoach what Sarah has twice" do
      story do
        taught
        dispute(%w[RFI ACCEPTED])
        refund_in_web_app(refunded)
        record_refund
        dispute(TAKEN)
        assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
        assert_equal "S$80 (off the coach's wallet; S$#{refunded / 100} of this payment was already refunded to the card, so the student gets " \
                     "S$#{(refunded + PRICE) / 100} back for the S$80 they paid; HiCoach bears S$#{refunded / 100})", staff_read_of_dispute("Open disputes")
        assert_match(/ and the bank took it back/, coach_lesson.dig("payment", "note"))
        assert_no_match(/goes back if the dispute is won/, [ *notices, coach_lesson.dig("payment", "note") ].join)
        assert_equal fee - refunded, hicoach_keeps(@airwallex)

        dispute(WON)
        assert_equal fee_taken - stays_off, in_wallet(t("2026-12-17 15:00")), "Sarah keeps what HiCoach refunded"
        assert_equal "The dispute is won. S$#{stays_off / 100} stays off your wallet, because Sarah already has it back from HiCoach.", coach_lesson.dig("payment", "note")
        assert_equal fee, hicoach_keeps(@airwallex)
      end
    end
  end

  test "a refund recorded when the coach has withdrawn the money: the wallet goes below zero" do
    story do
      taught
      withdraw_and_send
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(PRICE)
      record_refund
      assert_equal [ -PRICE, fee ], [ in_wallet(t("2026-12-20 12:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "a lesson paid half with credit: only the card's S$40 is refunded and comes off the coach" do
    story do
      taught(reserved_credit_minutes: 30)
      earned = in_wallet(t("2026-12-17 12:10"))
      assert_equal 4000, @airwallex.captured.sole.last
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(4000)
      assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund
      assert_equal earned - 4000, in_wallet(t("2026-12-17 14:00"))
      assert_equal 30, @lesson.reload.reserved_credit_minutes
    end
  end

  test "the S$40 HiCoach had decided on, refunded at Airwallex instead: it was off the coach already, and doesn't come off again" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(4000)
      assert_match(/own refund of this payment is still under way/, record_refund)
      CardRefundsJob.perform_now
      assert_equal "Airwallex may still have made HiCoach's own refund of S$40. Try again from 1:15 pm: HiCoach asks Airwallex again then.", record_refund
      travel 30.minutes
      record_refund
      Payments::SendRefund.by_hand!(CardRefund.sole, note: "Refunded S$40 in Airwallex's web app.", hicoach_paid_cents: CardRefund.sole.amount_cents, by: @staff, now: Time.current)
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
      assert_equal "S$80 charged to your card, S$40 went back, S$40 was settled another way", student_payment, "staff wrote that HiCoach paid S$40 besides"
      assert_match(/its refund is made there/, Payments::Chargeback.why_no_refund(CardRefund.sole))
      # The other S$40 is refunded there too.
      refund_in_web_app(4000)
      record_refund
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 15:00"))
      assert_equal "Sarah already got all of this payment back, so the S$40 isn't sent any more.", Payments::Chargeback.why_no_refund(CardRefund.sole)
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  test "S$80 HiCoach had decided on failed, then S$40 of it is refunded at Airwallex, then the rest: Sarah and Daniel read what went back" do
    story do
      taught
      decide(disagree, "refunded-60")
      dispute(%w[RFI ACCEPTED])
      CardRefundsJob.perform_now
      assert_equal "S$80 charged to your card, S$80 couldn't be sent back", student_payment
      travel 30.minutes
      refund_in_web_app(4000)
      record_refund
      assert_equal "S$80 charged to your card, S$40 went back, S$40 couldn't be sent back", student_payment
      assert_equal "HiCoach looked into it. S$80 didn't all go back to your card: S$40 couldn't be sent back.", student_lesson.dig("disagreement", "line")
      assert_equal "HiCoach looked into it. S$80 didn't all go back to Sarah's card: S$40 couldn't be sent back.", coach_lesson.dig("disagreement", "line")
      assert_equal "Sarah disputed this payment, so HiCoach gave money back. Nothing more comes off your wallet.", coach_lesson.dig("payment", "note")
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
      refund_in_web_app(4000)
      record_refund
      assert_equal "S$80 charged to your card, S$80 went back", student_payment
      assert_equal "HiCoach looked into it. S$80 went back to your card. The bank can take some days to show it.", student_lesson.dig("disagreement", "line")
      assert_equal "HiCoach looked into it. S$80 went back to Sarah's card and came off your wallet.", coach_lesson.dig("disagreement", "line")
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 15:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "a refund made by hand for something else after the enquiry came: only what staff say was for the enquiry comes off the coach" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      enquiry, other = refund_in_web_app(4000), refund_in_web_app(2000)
      assert_equal "Tick each refund that was made for the bank's enquiry.", record_refund(tick: [])
      assert_equal fee_taken, in_wallet(t("2026-12-17 13:00"))
      assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund(tick: [ enquiry ])
      assert_equal "Tick each refund that was made for the bank's enquiry.", record_refund(tick: [ enquiry ]), "it is recorded once"
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
      assert_equal [ enquiry ], CardDispute.sole.recorded_refund_ids
      get "/admin/disputes/#{CardDispute.sole.id}/refunds"
      assert_equal [ other ], css_select("input[name='refund_ids[]']").map { _1["value"] }
      assert_equal fee - 2000, hicoach_keeps(@airwallex), "HiCoach bears it until it is decided who pays (M177)"
    end
  end

  test "a second enquiry about the other S$40, a day later: its refund comes off the coach too" do
    story do
      taught
      dispute(%w[RFI ACCEPTED], 4000)
      refund_in_web_app(4000)
      assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund
      travel 1.day
      dispute(%w[RFI ACCEPTED], 4000, id: "second")
      assert_match(/finds no refund/, record_refund("second"), "the first enquiry's refund isn't the second's")
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-18 13:00"))
      refund_in_web_app(4000)
      assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund("second")
      assert_equal "There is no refund to record for this one.", record_refund("second")
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-18 14:00")), hicoach_keeps(@airwallex) ]
      assert_equal "S$80 charged to your card, S$80 went back", student_payment
    end
  end

  test "two enquiries about S$40 each, both refunded before staff record either, the later one first: each has its own S$40" do
    story do
      taught
      dispute(%w[RFI ACCEPTED], 4000)
      refund_in_web_app(4000)
      travel 1.day
      dispute(%w[RFI ACCEPTED], 4000, id: "second")
      refund_in_web_app(4000)
      assert_equal [ "S$40 is recorded as refunded for the bank's enquiry." ] * 2, [ record_refund("second"), record_refund ]
      assert_equal [ 4000, 4000 ], CardDispute.pluck(:refunded_cents)
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-18 14:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "a S$40 refund that failed and two enquiries of S$40, both refunded: only one of them stands in for the one that failed" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI ACCEPTED], 4000)
      CardRefundsJob.perform_now
      travel 30.minutes
      refund_in_web_app(4000)
      record_refund
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
      travel 1.day
      dispute(%w[RFI ACCEPTED], 4000, id: "second")
      refund_in_web_app(4000)
      assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund("second")
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-18 14:00")), hicoach_keeps(@airwallex) ]
      assert_equal "S$80 charged to your card, S$80 went back", student_payment
    end
  end

  # CaptureMethod "early": the bank took the S$80 on 12 Dec, before the lesson (Payments::TakenEarly).
  test "money taken before the lesson and refunded: it can't be recorded until Daniel has earned it, and then comes off" do
    story do
      taken_early
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(PRICE)
      wait = "S$80 was taken before the lesson, and Daniel hasn't earned it yet. Record the refund once the lesson on Thu 17 Dec, 10:00 am is over and charged. " \
             "If it is cancelled, Sarah can get credit as well as the refund: settle that by hand."
      assert_equal [ wait, 0 ], [ record_refund, CardDispute.sole.refunded_cents ]
      assert_select "a[href$='/refunds']", count: 0
      assert_includes css_select("[aria-label='Disputes that are over']").text.squish, wait

      settle(@lesson.ends_at)
      travel_to t("2026-12-17 12:00")
      assert_equal fee_taken, in_wallet(t("2026-12-17 12:00"))
      assert_equal "S$80 is recorded as refunded for the bank's enquiry.", record_refund
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 14:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "money taken before the lesson and refunded, then the lesson is cancelled: it isn't recorded as if it came off Daniel" do
    story do
      taken_early
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(PRICE)
      Lessons::CancelByStudent.new(sarah, @lesson.reload, scope: "this_lesson", now: Time.current).call
      CardHoldsJob.perform_now
      assert_equal [ "There is no refund to record for this one.", 0 ], [ record_refund, CardDispute.sole.refunded_cents ]
    end
  end

  # M178. Airwallex gives what the bank takes the enquiry's own number, or a new one.
  %w[dispute another].each do |number|
    kind = number == "dispute" ? "the same number" : "a new number"

    test "S$40 refunded for an enquiry, then the bank takes the same S$40 (#{kind}): Daniel gives it back once, and wins nothing back" do
      story do
        taught
        dispute(%w[RFI ACCEPTED], 4000)
        refund_in_web_app(4000)
        record_refund
        said = notices
        dispute(TAKEN, 4000, id: number)
        assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
        assert_equal [ said, "S$80 charged to your card, S$40 went back, S$40 taken back by the bank" ], [ notices, student_payment ]
        staff_read(t("2026-12-17 14:30"))
        get "/admin/disputes"
        assert_includes css_select("main").text.squish, "HiCoach bears S$40; HiCoach refunded S$40 for the bank's enquiry too: ask Airwallex whether the bank gives it back"

        dispute(LOST, 4000, id: number)
        assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 15:00"))
        dispute(WON, 4000, id: number)
        assert_equal [ fee_taken - 4000, said ], [ in_wallet(t("2026-12-17 16:00")), notices ]
        assert_won_and_stays_off
      end
    end

    test "the bank asks about S$80, S$40 is refunded, then it takes the other S$40 (#{kind}): Daniel gives back S$80, and S$40 of it comes back when it is won" do
      story do
        taught
        dispute(%w[RFI ACCEPTED])
        refund_in_web_app(4000)
        record_refund
        dispute(TAKEN, 4000, id: number)
        assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 14:00")), hicoach_keeps(@airwallex) ]
        dispute(WON, 4000, id: number)
        assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 15:00"))
        # Under one number, nothing says which S$40 came back.
        refunded = number == "dispute" ? "Disputed payment, Sarah Koh" : "Dispute won, already refunded, Sarah Koh"
        assert_equal [ [ "Disputed payment returned, Sarah Koh", 4000 ], [ "Disputed payment, Sarah Koh", -4000 ], [ refunded, -4000 ] ].sort,
                     coach_reads("wallet")["earnings"].map { _1.values_at("title", "amount_cents") }.select { _1.first.start_with?("Disput") }.sort
      end
    end
  end

  test "the bank takes S$40 under a new number before staff record the same S$40: it comes off once, and stays off when the bank's is won" do
    story do
      taught
      dispute(%w[RFI ACCEPTED], 4000)
      refund_in_web_app(4000)
      travel 1.minute
      dispute(TAKEN, 4000, id: "another")
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 13:00"))
      record_refund
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
      said = notices
      dispute(WON, 4000, id: "another")
      assert_equal [ fee_taken - 4000, said ], [ in_wallet(t("2026-12-17 15:00")), notices ], "nothing changes for Daniel, so he isn't told"
      assert_won_and_stays_off
      # Dropped by the bank is as good as won.
      dispute(%w[CHARGEBACK REVERSED], 4000, id: "another")
      assert_won_and_stays_off
      # The bank asks once more: that comes first on the page.
      dispute(%w[RFI REQUIRES_RESPONSE], 4000, id: "third")
      assert_match(/bank is asking about this payment/, coach_lesson.dig("payment", "note"))
    end
  end

  test "the bank has S$40, then asks about the other S$40, which HiCoach refunds: Sarah has S$80 and Daniel gives back S$80, S$40 of it until the bank's is won" do
    story do
      taught
      dispute(TAKEN, 4000, id: "first")
      dispute(%w[RFI REQUIRES_RESPONSE], 4000)
      dispute(%w[RFI ACCEPTED], 4000)
      refund_in_web_app(4000)
      record_refund
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 14:00")), hicoach_keeps(@airwallex) ]
      dispute(WON, 4000, id: "first")
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 15:00"))
      # The bank takes the enquiry's S$40 as well, under one more number: that is the refunded money again.
      dispute(TAKEN, 4000, id: "third")
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 16:00"))
      dispute(TAKEN, 4000, id: "first")
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 17:00"))
    end
  end

  test "a S$40 refund that failed, S$40 refunded for an enquiry instead, then the bank takes that S$40 (a new number): S$40 in all" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI ACCEPTED], 4000)
      CardRefundsJob.perform_now
      travel 30.minutes
      refund_in_web_app(4000)
      record_refund
      dispute(TAKEN, 4000, id: "another")
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 14:00"))
    end
  end

  test "refunded and not recorded, then the bank takes it and HiCoach wins: it can still be recorded" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(PRICE)
      dispute(TAKEN)
      get "/admin/disputes"
      assert_select "[aria-label='Open disputes'] a[href$='/refunds']", count: 1
      dispute(WON)
      assert_equal fee_taken, in_wallet(t("2026-12-17 13:00"))
      get "/admin/disputes"
      assert_select "[aria-label='Open disputes'] a[href$='/refunds']", count: 1
      assert_equal "S$80 is recorded as refunded for the bank's enquiry.", record_refund
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 14:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "HiCoach's own S$40 refund reads failed but was made, and another S$40 is recorded: Sarah has S$80, and Daniel gives back S$80" do
    story do
      taught
      decide(disagree, "refunded-30")
      own = CardRefund.sole
      own.update!(status: "failed", failure_reason: "Airwallex's answer was lost")
      made = @airwallex.create_refund(own.intent_id, amount_cents: 4000, request_id: own.request_id).id
      @airwallex.refund_becomes(made, "ACCEPTED")
      dispute(%w[RFI ACCEPTED])
      travel 30.minutes
      web = refund_in_web_app(4000)
      assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund
      assert_equal [ [ web ], "done" ], [ CardDispute.sole.recorded_refund_ids, own.reload.status ]
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 14:00")), hicoach_keeps(@airwallex) ]
      assert_equal "S$80 charged to your card, S$80 went back", student_payment
    end
  end

  test "HiCoach's own S$40 refund failed and was paid by PayNow, and another S$40 is recorded: it doesn't stand in for the first" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      @airwallex.refund_becomes(@airwallex.refunds.keys.sole, "FAILED")
      CardRefundsJob.perform_now
      Payments::SendRefund.by_hand!(CardRefund.sole, note: "Paid by PayNow", hicoach_paid_cents: CardRefund.sole.amount_cents, by: @staff, now: Time.current)
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(4000)
      get "/admin/disputes/#{CardDispute.sole.id}/refunds"
      assert_select ".admin-hint", /S\$40 of HiCoach's own was settled by hand: "Paid by PayNow"/
      record_refund
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
    end
  end

  test "S$40 went back for the enquiry, and staff settled HiCoach's own S$40 with another refund at Airwallex: ticking the first takes S$80 in all" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[RFI ACCEPTED], 4000)
      CardRefundsJob.perform_now
      travel 30.minutes
      enquiry = refund_in_web_app(4000)
      refund_in_web_app(4000)
      Payments::SendRefund.by_hand!(CardRefund.sole, note: "Refunded S$40 at Airwallex", hicoach_paid_cents: CardRefund.sole.amount_cents, by: @staff, now: Time.current)
      record_refund(tick: [ enquiry ])
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 14:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "S$40 went back for the enquiry before staff decided on the other S$40, which failed: Daniel pays both, each once" do
    story do
      taught
      report = disagree
      dispute(%w[RFI ACCEPTED])
      travel_to t("2026-12-17 12:30")
      refund_in_web_app(4000)
      travel_to t("2026-12-17 12:45")
      Disagreements::Decide.new(report.reload, choice: "refunded-60", decision: "Decided.", by: @staff, now: Time.current, by_hand_cents: 4000, by_hand_paid_by: "coach").call
      CardRefundsJob.perform_now
      assert_equal [ 4000, "failed" ], CardRefund.sole.then { [ _1.amount_cents, _1.status ] }
      # Staff said that Daniel pays the first too.
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 13:00"))
      travel 30.minutes
      assert_match(/staff said who pays it/, record_refund)
      assert_equal fee_taken - PRICE, in_wallet(t("2026-12-17 14:00"))
      # The one that failed is still Sarah's, and nothing more comes off for it.
      refund_in_web_app(4000)
      assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund
      assert_equal [ fee_taken - PRICE, fee ], [ in_wallet(t("2026-12-17 15:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "the morning's comparison with Airwallex knows a refund that staff recorded, and tells of one they didn't" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      recorded, other = refund_in_web_app(4000), refund_in_web_app(2000)
      record_refund(tick: [ recorded ])
      @airwallex.transactions = [ recorded, other ].zip([ 4000, 2000 ]).map do |id, cents|
        Payments::Transaction.new(source_id: id, type: "REFUND", amount_cents: -cents, fee_cents: 0, currency: "SGD", at: Time.current)
      end
      said = Payments::CompareBooks.new(from: t("2026-12-17 12:00"), to: t("2026-12-18 12:00")).call[:differences]
      assert_equal [ "Airwallex has a refund of S$20.00 that HiCoach doesn't have like that (#{other})" ], said
    end
  end

  test "a removed coach's last payout waits until the refund is recorded, or staff say that none was made" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      coach.update!(removed_at: Time.current)
      staff_read(t("2027-01-01 09:00"))
      waits = -> { Coach::RemovedPayout.new(coach.reload, now: Time.current).waits_for }
      assert_equal "Waits until the refund for a bank's enquiry is recorded on Disputes, or staff say there that none was made", waits.call
      get "/admin/disputes"
      assert_select "form[action$='/no_refund'] button", "No refund was made"
      refund_in_web_app(4000)
      record_refund
      assert waits.call, "the other S$40 can still be refunded"
      assert_select "form[action$='/no_refund'] button", "No other refund was made"

      StaffMember.update_all(approves_payouts: false)
      post "/admin/disputes/#{CardDispute.sole.id}/no_refund"
      assert_equal "Only staff named to approve payouts can say that.", flash[:alert]
      assert waits.call
      StaffMember.update_all(approves_payouts: true)
      2.times { post "/admin/disputes/#{CardDispute.sole.id}/no_refund" }
      assert_equal "There is no refund to record for this one.", flash[:alert]
      assert_nil waits.call
      follow_redirect!
      assert_select "td", /No other refund made, says #{@staff.name}/
      # One made after all is still recorded, and whether that was all is asked again.
      refund_in_web_app(1000)
      record_refund
      assert waits.call
      assert_select "td", text: /No other refund made/, count: 0
      refund_in_web_app(3000)
      assert_equal "S$80 is recorded as refunded for the bank's enquiry.", record_refund
    end
  end

  test "no refund was made, say staff, and the coach is removed after that: they are asked again before the last payout" do
    story do
      taught
      dispute(%w[RFI ACCEPTED])
      staff_read(t("2026-12-18 09:00"))
      say_none = -> { post "/admin/disputes/#{CardDispute.sole.id}/no_refund" }
      say_none.call
      assert_equal 0, StaffWork.disputes_count
      coach.update!(removed_at: t("2026-12-19 09:00"))
      staff_read(t("2027-01-03 09:00"))
      waits = -> { Coach::RemovedPayout.new(coach.reload, now: Time.current).waits_for }
      assert_equal "Waits until the refund for a bank's enquiry is recorded on Disputes, or staff say there that none was made", waits.call
      get "/admin/disputes"
      assert_select "[aria-label='Open disputes'] form[action$='/no_refund'] button", text: "No refund was made"
      assert_equal 1, StaffWork.disputes_count
      last_payout = -> { Coach::RemovedPayout.sweep(now: Time.current) }
      assert_no_difference("coach.withdrawals.count") { last_payout.call }
      say_none.call
      assert_nil waits.call
      assert_difference("coach.withdrawals.count", 1) { last_payout.call }
      assert_equal 0, StaffWork.disputes_count
    end
  end

  # The same S$40 made by hand can be told to HiCoach on two pages: Disagreements (who pays?) and Disputes (record it).
  { "coach" => 4000, "hicoach" => 0 }.each do |paid_by, off|
    test "S$40 made by hand, the #{paid_by} pays it by the decision: it can't be recorded for the bank's enquiry too" do
      story do
        taught
        report = disagree
        dispute(%w[RFI ACCEPTED])
        travel_to t("2026-12-17 12:30")
        refund_in_web_app(4000)
        travel_to t("2026-12-17 12:45")
        Disagreements::Decide.new(report.reload, choice: "unchanged", decision: "Decided.", by: @staff, now: Time.current, by_hand_cents: 4000, by_hand_paid_by: paid_by).call
        assert_equal fee_taken - off, in_wallet(t("2026-12-17 13:00"))
        assert_equal "S$40 went back at Airwallex, and staff said who pays it when they decided the disagreement about this lesson. " \
                     "It isn't recorded again, and HiCoach finds no other refund.", record_refund
        assert_equal [ fee_taken - off, 0 ], [ in_wallet(t("2026-12-17 14:00")), CardDispute.sole.refunded_cents ]
        # Another one is another one.
        refund_in_web_app(4000)
        assert_equal "S$40 is recorded as refunded for the bank's enquiry.", record_refund
        assert_equal [ fee_taken - off - 4000, fee - 4000 + off ], [ in_wallet(t("2026-12-17 15:00")), hicoach_keeps(@airwallex) ]
      end
    end
  end

  test "S$40 recorded for the bank's enquiry, then the disagreement is decided: staff aren't asked who pays it, only for S$20 made since" do
    story do
      taught
      report = disagree
      dispute(%w[RFI ACCEPTED])
      travel_to t("2026-12-17 12:30")
      refund_in_web_app(4000)
      record_refund
      assert_equal fee_taken - 4000, in_wallet(t("2026-12-17 12:40"))
      Disagreement.transaction do
        decide(report, "unchanged")
        assert_equal [ 0, nil ], report.reload.values_at(:by_hand_cents, :by_hand_coach_cents)
        raise ActiveRecord::Rollback
      end
      other = refund_in_web_app(2000)
      assert_equal "Nothing is decided yet. S$20 of this payment already went back at Airwallex. Say who pays it.", assert_raises(Admin::Refused) { decide(report, "unchanged") }.message
      Disagreements::Decide.new(report.reload, choice: "unchanged", decision: "Decided.", by: @staff, now: Time.current, by_hand_cents: 2000, by_hand_paid_by: "coach").call
      assert_equal [ [ other ], 2000 ], report.reload.values_at(:by_hand_refund_ids, :by_hand_coach_cents)
      assert_equal [ fee_taken - 6000, fee ], [ in_wallet(t("2026-12-17 14:00")), hicoach_keeps(@airwallex) ]
    end
  end

  test "once the refund of an enquiry is recorded, a disagreement can't give the money back a second time" do
    story do
      taught
      report = disagree
      dispute(%w[RFI ACCEPTED])
      refund_in_web_app(PRICE)
      record_refund
      assert_equal %w[unchanged], Disagreements::Decide.choices(report.reload, now: Time.current).map(&:last)
    end
  end

  test "what HiCoach sent itself, or refunded before the enquiry, isn't recorded, nor by staff who don't approve payouts" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefundsJob.perform_now
      @airwallex.refund_becomes(@airwallex.refunds.keys.sole, "ACCEPTED")
      CardRefundsJob.perform_now
      refund_in_web_app(1000)
      travel 1.hour
      dispute(%w[RFI ACCEPTED])
      assert_match(/finds no refund of this payment at Airwallex since the enquiry came/, record_refund)

      refund_in_web_app(1000)
      StaffMember.update_all(approves_payouts: false)
      get "/admin/disputes"
      assert_select "a[href$='/refunds']", count: 0
      assert_equal "Only staff named to approve payouts can record a refund.", record_refund
      assert_equal 0, CardDispute.sole.refunded_cents
    end
  end

  test "staff settle a refund by hand: it says who, when and what they checked, moves no money, is never sent, and leaves the count" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(%w[CHARGEBACK REQUIRES_RESPONSE])
      CardRefundsJob.perform_now
      refund = CardRefund.sole
      by_hand = ->(note, answer = "yes", paid: "40.00") { post "/admin/disagreements/refunds/#{refund.id}/by_hand", params: { note: note, hicoach_paid: answer, paid: paid }; follow_redirect! }
      get "/admin/disagreements"
      assert_select "form[action$='by_hand']", count: 0
      by_hand.call("Refunded there.")
      assert_match(/Wait until the dispute is over/, css_select("[role=alert], .admin-alert").text)
      assert_not refund.reload.settled_by_hand?

      dispute(%w[RFI CHALLENGED])
      travel 31.minutes
      money = -> { [ CoachEarning.sum(:amount_cents), CreditBatch.count, @airwallex.refunds.size ] }
      before = money.call
      by_hand.call(" ")
      assert_not refund.reload.settled_by_hand?
      by_hand.call("Refunded in its web app.", nil)
      assert_includes css_select("[role=alert], .admin-alert").text, "Say whether Sarah Koh got this money from HiCoach."
      { "" => "Write how much HiCoach paid", "0" => "Write how much HiCoach paid", "40.01" => "can't have paid more of this than S$40",
        "30" => "The bank gave nothing of this payment back" }.each do |paid, why|
        by_hand.call("Refunded in its web app.", paid: paid)
        assert_includes css_select("[role=alert], .admin-alert").text, why
      end
      by_hand.call("The bank paid it.", "no")
      assert_includes css_select("[role=alert], .admin-alert").text, "The bank gave nothing of this payment back"
      assert_not refund.reload.settled_by_hand?
      get "/admin/disagreements"
      assert_includes response.body, "Disagreements (1)"
      assert_equal "40.00", css_select("form[action$='by_hand'] input[name=paid]").sole["value"]
      # The answer is in each button's address, for the page switches its buttons off when a form is sent. Neither is chosen before.
      assert_equal [ [ "Yes, HiCoach paid it", "yes" ], [ "No, the bank's money covers it", "no" ] ],
                   css_select("form[action$='by_hand'] button").map { [ _1.text, _1["formaction"][/hicoach_paid=(\w+)/, 1] ] }
      by_hand.call("Airwallex says it is closed. Refunded in its web app, 17 Dec.")
      assert_equal [ @staff, "failed" ], [ refund.reload.settled_by, refund.status ]
      assert_no_match "Disagreements (", response.body
      assert_select "[aria-label='Refunds settled by hand'] tr", /S\$40.*Sarah Koh.*HiCoach.*Refunded in its web app, 17 Dec\..*Thu 17 Dec 2026, 1:16 pm, #{@staff.name}/m
      assert_equal before, money.call
      assert_equal "S$80 charged to your card, S$40 was settled another way", student_payment
      assert_equal "HiCoach looked into it. S$40 was settled another way.", student_lesson.dig("disagreement", "line")

      dispute(WON)
      assert_raises(Admin::Refused) { Payments::SendRefund.again!(refund, by: @staff) }
      assert_raises(Admin::Refused) { Payments::SendRefund.by_hand!(refund, note: "Again", hicoach_paid_cents: refund.amount_cents, by: @staff, now: Time.current) }
      CardRefundsJob.perform_now
      assert_equal before, money.call

      dispute(LOST)
      get "/admin/disputes"
      assert_includes response.body, "S$40 was already settled by hand, and HiCoach paid it (see Disagreements): check that nobody got it twice"
    end
  end

  test "HiCoach wins the dispute after staff opened the page: Mark as settled marks nothing, and the S$40 can be sent" do
    story do
      taught
      decide(disagree, "refunded-30")
      dispute(LOST)
      CardRefundsJob.perform_now
      travel 31.minutes
      press = lambda do |answer, **paid|
        form = css_select("form[action$='by_hand']").sole
        button = form.css("button").find { _1.text.start_with?(answer) }
        hidden = form.css("input[name=seen]").to_h { [ _1["name"], _1["value"] ] }
        -> { post button["formaction"], params: hidden.merge("note" => "The bank gave it back.", **paid); follow_redirect! }
      end
      get "/admin/disagreements"
      assert_includes response.body, "so the S$40 isn&#39;t sent any more"
      old_page = press.call("No")

      dispute(WON)
      old_page.call
      assert_not CardRefund.sole.settled_by_hand?
      assert_match "What this page says about the S$40 has changed since you opened it, so nothing was marked. Read it again below.",
                   css_select("[role=alert], .admin-alert").text
      assert_select "button", "Send it again"

      press.call("Yes", "paid" => "40.00").call
      assert CardRefund.sole.settled_by_hand?, "pressed again on the page as it is now"
    end
  end

  test "only staff named to approve payouts can mark a refund as settled by hand" do
    story do
      taught
      decide(disagree, "refunded-30")
      CardRefund.sole.update!(status: "failed", failure_reason: "Card closed", airwallex_id: "rfd_1")
      StaffMember.update_all(approves_payouts: false)
      get "/admin/disagreements"
      assert_select "form[action$='by_hand']", count: 0
      assert_raises(Admin::Refused) { Payments::SendRefund.by_hand!(CardRefund.sole, note: "Paid", hicoach_paid_cents: CardRefund.sole.amount_cents, by: @staff, now: Time.current) }
      assert_not CardRefund.sole.settled_by_hand?

      StaffMember.update_all(approves_payouts: true)
      Payments::SendRefund.by_hand!(CardRefund.sole, note: "Paid by PayNow", hicoach_paid_cents: CardRefund.sole.amount_cents, by: @staff, now: Time.current)
      assert_equal "HiCoach settled S$40 for Sarah another way. It stays off your wallet.", coach_lesson.dig("payment", "note")
    end
  end

  { LOST => "The bank gave Sarah S$955 of this payment back, so the S$955 isn't sent any more.", WON => nil }.each do |ended, why|
    test "a package payment that never became a purchase, #{ended.last.downcase} at the bank: S$955 goes back once" do
      story do
        travel_to t("2026-12-17 12:00")
        package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
        failed = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: sarah, hours: 10, price_cents: 95_500,
                                         expiry_weeks: 52, payout: "per_lesson", status: "failed", failure_code: "abandoned", intent_id: "int_failed")
        @airwallex.captured << [ failed.intent_id, 95_500 ]
        dispute(TAKEN)
        failed.card_refunds.create!(amount_cents: 95_500)
        CardRefundsJob.perform_now
        assert_empty @airwallex.refunds
        get "/admin/disputes"
        assert_select "[aria-label='Open disputes'] tbody tr", /not bought: the payment failed.*S\$955 \(nothing was bought with this payment, so nothing comes off the coach's wallet; S\$955 to give back isn't sent while the bank has it: see Disagreements\)/m
        assert_select "a", text: "Evidence", count: 0
        get "/admin/disputes/#{CardDispute.sole.id}/evidence"
        assert_response :not_found

        dispute(ended)
        assert_equal [ why || due("S$955"), why.nil? ], staff_read_of_refund
        next if why

        Payments::SendRefund.again!(CardRefund.sole, by: @staff)
        CardRefundsJob.perform_now
        assert_equal [ 95_500 ], @airwallex.refunds.values.map { _1[:amount_cents] }
        get "/admin/disputes"
        assert_includes response.body, "S$955 was already sent back, so say that in the answer at Airwallex"
      end
    end
  end

  # The coach gave S$40 back for the refund, and the dispute takes at most the other S$40 off them.
  { 4000 => nil, 5000 => "The bank gave Sarah S$50 of this payment back. S$30 of the S$40 is still Sarah's, so settle that by hand.",
    8000 => "The bank gave Sarah S$80 of this payment back, so the S$40 isn't sent any more." }.each do |cents, why|
    test "a refund the card refused, then a dispute of #{Copy.money(cents)} that is lost: #{why ? "it isn't sent again" : "all of it is still the student's, so it is"}" do
      story do
        taught
        decide(disagree, "refunded-30")
        CardRefundsJob.perform_now
        @airwallex.refund_becomes(@airwallex.refunds.keys.sole, "FAILED", failure_reason: "Card closed")
        CardRefundsJob.perform_now
        assert_equal "S$80 charged to your card, S$40 couldn't be sent back", student_payment
        assert_equal "S$40 couldn't be sent back to Sarah's card. It stays off your wallet, for Sarah.", coach_lesson.dig("payment", "note")

        dispute(%w[RFI REQUIRES_RESPONSE], cents)
        assert_match(/can't be sent now/, staff_read_of_refund.first)
        dispute(LOST, cents)
        assert_equal [ why, why.nil? ], staff_read_of_refund
        again = -> { Payments::SendRefund.again!(CardRefund.sole, by: @staff) }
        if why then assert_equal why, assert_raises(Admin::Refused, &again).message
        else
          again.call
          CardRefundsJob.perform_now
          assert_equal [ "FAILED", "RECEIVED" ], @airwallex.refunds.values.map { _1[:state] }
          assert_equal fee, hicoach_keeps(@airwallex)
        end
      end
    end
  end

  test "a bank dispute of a lesson that is over when HiCoach hears of it: nobody reads that it may come back" do
    story do
      taught
      dispute(%w[PRE_CHARGEBACK ACCEPTED])
      books_agree(t("2026-12-17 13:00"))
      lost = "Sarah disputed this payment and the bank took it back. S$80 is off your wallet."
      assert_equal lost, coach_lesson.dig("payment", "note")
      assert_equal [ lost ], notices, "told once, that it is gone"
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  # The coach is paid S$955 at once, or for each hour used. One hour is used, then the bank takes the payment.
  { "upfront" => [ "S$%s is off your wallet for the 9 h not used, and goes back if the dispute is won.", "S$%s is off your wallet for the 9 h not used." ],
    "per_lesson" => [ "The 9 h not used can't be booked, and pays you nothing unless the dispute is won.", "The 9 h not used can't be booked, and pays you nothing." ]
  }.each do |payout, (said_open, said_over)|
    test "a bank dispute of a package paid #{payout}, won: the credit and the money come back" do
      story do
        package_used_once(payout)
        before = books_agree(t("2026-12-17 12:30")).values_at("available_cents", "pending_cents").sum
        assert_equal 1, renewals.size
        dispute(TAKEN)
        after = books_agree(t("2026-12-17 13:00")).values_at("available_cents", "pending_cents").sum
        assert_includes notices, "Sarah disputed the payment for 10 hours of tennis and the bank took it back. #{format(said_open, Copy.money(before - after).delete('S$'))}"
        assert_equal payout == "per_lesson", before == after
        assert_empty renewals, "nothing renews while the bank has its payment, so nothing says it does"
        assert_no_match "renews automatically", home_page
        dispute(WON)
        assert_equal before, books_agree(t("2026-12-18 13:00")).values_at("available_cents", "pending_cents").sum
        assert_equal [ true ], renewals.map { _1["auto_renew"] }
        assert_match "renews automatically", home_page
        travel_to(t("2027-12-20 09:00")) { Packages::Earn.expired(now: Time.current) }
        books_agree(t("2027-12-20 10:00"))
        assert_equal PackagePurchase.last.charged_cents - PackagePurchase.last.coach_cents, hicoach_keeps(@airwallex)
      end
    end

    test "a bank dispute of a package paid #{payout}, lost: the coach is told once what it means for the wallet" do
      story do
        package_used_once(payout)
        dispute(TAKEN)
        before = books_agree(t("2026-12-17 13:00"))
        2.times { dispute(LOST) }
        assert_equal before.values_at("available_cents", "pending_cents"), books_agree(t("2026-12-18 13:00")).values_at("available_cents", "pending_cents")
        what = if payout == "upfront" then "the #{Copy.money(CardDispute.sole.credit_cents)} already off your wallet for the 9 h not used stays off. It isn't taken again."
        else "the 9 h not used can't be booked and pays you nothing. Nothing comes off your wallet."
        end
        assert_equal 1, notices.count("The dispute of Sarah's payment for 10 hours of tennis wasn't won, so #{what}")
      end
    end

    test "a bank dispute of a package paid #{payout}, over when HiCoach hears of it, and what was used is then paid by hand" do
      story do
        package_used_once(payout)
        before = books_agree(t("2026-12-17 12:30")).values_at("available_cents", "pending_cents").sum
        dispute(LOST)
        after = books_agree(t("2026-12-17 13:00")).values_at("available_cents", "pending_cents").sum
        assert_includes notices, "Sarah disputed the payment for 10 hours of tennis and the bank took it back. #{format(said_over, Copy.money(before - after).delete('S$'))}"
        assert_empty renewals
        owed = UnpaidCharge.owing.sole
        Payments::Unpaid.mark_paid(owed, to: "hicoach", by: @staff, now: Time.current)
        assert_equal after, books_agree(t("2026-12-17 14:00")).values_at("available_cents", "pending_cents").sum, "the coach had been paid for it"
        assert_operator hicoach_keeps(@airwallex, by_hand: owed.amount_cents), :>=, 0
      end
    end
  end

  # --- Paid by hand ---

  { "hicoach" => [ "S$80 paid to HiCoach", "S$80 paid to HiCoach" ], "coach" => [ "S$80 paid to you directly", "S$80 paid to Daniel" ] }.each do |to, (coach_reads_it, student_reads_it)|
    test "a lesson the card didn't pay for, marked paid to the #{to} by hand" do
      story do
        declined
        assert_equal [ 0, "S$80 for a lesson isn't paid yet. Your share is added once the student pays." ],
                     books_agree(t("2026-12-17 12:30")).values_at("pending_cents", "unpaid_line")
        Payments::Unpaid.mark_paid(UnpaidCharge.owing.sole, to: to, by: @staff, now: Time.current)
        wallet = books_agree(t("2026-12-17 13:00"))
        assert_equal [ to == "hicoach" ? fee_taken : 0, nil ], wallet.values_at("pending_cents", "unpaid_line")
        assert_equal [ coach_reads_it, student_reads_it ], [ coach_lesson.dig("payment", "line"), student_payment ]
        assert_equal to == "hicoach" ? fee : 0, hicoach_keeps(@airwallex, by_hand: to == "hicoach" ? PRICE : 0)
      end
    end
  end

  test "a lesson HiCoach pays the coach for, that the student then pays HiCoach by hand: the coach is paid once" do
    story do
      declined
      Payments::Unpaid.cover(UnpaidCharge.owing.sole, by: @staff, now: Time.current)
      assert_equal fee_taken, books_agree(t("2026-12-17 13:00"))["pending_cents"]
      assert_equal "Sarah hasn't paid for this lesson yet. HiCoach has paid you for it.", coach_lesson.dig("payment", "note")
      assert_equal "S$80 not paid yet", student_payment
      assert_equal(-fee_taken, hicoach_keeps(@airwallex))
      Payments::Unpaid.mark_paid(UnpaidCharge.owing.sole, to: "hicoach", by: @staff, now: Time.current)
      assert_equal fee_taken, books_agree(t("2026-12-17 14:00"))["pending_cents"]
      assert_equal [ "S$80 paid to HiCoach" ] * 2, [ coach_lesson.dig("payment", "line"), student_payment ]
      assert_equal fee, hicoach_keeps(@airwallex, by_hand: PRICE)
    end
  end

  # --- Below zero, and payouts ---

  test "a wallet below zero can't be withdrawn from, and the next lesson brings it back" do
    story do
      taught
      withdraw_and_send
      @airwallex.payout_becomes(@airwallex.payouts.keys.sole, "PAID")
      Payouts::Sync.new(Payout.last, now: Time.current).call
      dispute(LOST)
      wallet = books_agree(t("2026-12-20 12:00"))
      assert_equal [ -PRICE, "You owe S$80 for a payment a student gets back. It comes off your next earnings, and you can withdraw again once it's cleared." ],
                   wallet.values_at("available_cents", "owed_line")
      assert_raises(Requests::Refused) { Coach::Withdraw.new(coach, now: Time.current).call }

      2.times { |i| teach_another(t("2026-12-22 10:00") + i.days) }
      wallet = books_agree(t("2026-12-26 12:00"))
      assert_equal [ (2 * fee_taken) - PRICE, nil ], wallet.values_at("available_cents", "owed_line")
      assert_equal (2 * fee_taken) - PRICE, Coach::Withdraw.new(coach, now: Time.current).call.amount_cents
      books_agree(t("2026-12-26 12:01"))
      assert_equal 3 * fee, hicoach_keeps(@airwallex)
    end
  end

  test "a payout that fails is sent again, and paid" do
    story do
      taught
      withdraw_and_send
      fail_payout
      assert_includes notices, "S$76.12 to your DBS / POSB account ending 4321 couldn't be paid: check your bank account, and HiCoach will send it again."
      assert_equal [ 0, fee_taken ], books_agree(t("2026-12-20 12:00")).then { [ _1["available_cents"], _1["withdrawals"].sole["amount_cents"] ] }
      send_payouts(t("2026-12-20 13:00"))
      @airwallex.payout_becomes(@airwallex.payouts.keys.last, "PAID")
      Payouts::Sync.new(Payout.order(:created_at).last, now: Time.current).call
      assert_equal "Paid on Sun 20 Dec", books_agree(t("2026-12-20 14:00"))["withdrawals"].sole["line"]
      assert_equal [ fee_taken ] * 2, @airwallex.payouts.values.map { _1[:amount_cents] }
      assert_includes notices, "S$76.12 was paid to your DBS / POSB account ending 4321."
    end
  end

  test "a payment goes back while the payout is with the bank, and the payout fails: the coach reads what is sent again" do
    story do
      taught
      withdraw_and_send
      dispute(TAKEN, 4000)
      fail_payout
      assert_includes notices, "S$76.12 to your DBS / POSB account ending 4321 couldn't be paid: check your bank account, and HiCoach will send it again, " \
                               "less S$40 for a payment a student gets back."
      books_agree(t("2026-12-20 12:00"))
      send_payouts(t("2026-12-20 13:00"))
      assert_equal fee_taken - 4000, @airwallex.payouts.values.last[:amount_cents]
    end
  end

  test "all of a failed payout goes to a payment that went back: the coach reads that it isn't sent again" do
    story do
      taught
      withdraw_and_send
      dispute(TAKEN)
      fail_payout
      assert_includes notices, "S$76.12 to your DBS / POSB account ending 4321 couldn't be paid. It isn't sent again, because it covers a payment a student gets back."
      wallet = books_agree(t("2026-12-20 12:00"))
      assert_equal fee_taken - PRICE, wallet["available_cents"]
      assert_equal [ [ 0, "Couldn't be paid. It isn't sent again: the S$76.12 covers a payment a student gets back" ] ], wallet["withdrawals"].map { _1.values_at("amount_cents", "line") }
      assert_raises(Admin::Refused) { send_payouts(t("2026-12-20 13:00")) }
      assert_equal 1, @airwallex.payouts.size

      # Staff still read what it was for, that it failed and what took it.
      get "/admin/payouts"
      row = css_select("[aria-label='Payouts lately'] tbody tr").sole
      assert_match(/S\$76\.12.*Failed .*Invalid account\s+Not sent again: what came off the wallet took all of it\. Since the coach asked for it:\s+S\$80, disputed payment, Sarah Koh \(dispute dispute\)/m, row.text)
      assert_select row, "a[href=?]", evidence_admin_dispute_path(CardDispute.sole)
      assert_includes response.body, "Nothing to send."
    end
  end

  # --- Credit staff extend, a code HiCoach pays for, and two years ---

  test "credit staff extend pays the coach a year later, once, in that year's statement" do
    story do
      package_used_once("per_lesson")
      batch = PackagePurchase.last.credit_batch
      staff_read(t("2027-06-01 09:00"))
      before = books_agree(Time.current).values_at("available_cents", "pending_cents")
      was = batch.expires_on
      Admin::ExtendCredit.call(batch, to: was + 60, reason: "Injured.", by: @staff, now: Time.current)
      assert_equal before, books_agree(t("2027-06-01 10:00")).values_at("available_cents", "pending_cents"), "no money moves"
      Packages::Earn.expired(now: (was + 1).in_time_zone + 9.hours)
      assert_equal before, books_agree((was + 1).in_time_zone + 10.hours).values_at("available_cents", "pending_cents"), "it hasn't expired"
      over = (was + 61).in_time_zone + 9.hours
      2.times { Packages::Earn.expired(now: over) }
      books_agree(over + 1.hour)
      purchase = PackagePurchase.last
      assert_equal purchase.coach_cents, CoachEarning.where(coach_profile: coach).sum(:amount_cents)
      assert_equal purchase.charged_cents - purchase.coach_cents, hicoach_keeps(@airwallex)
    end
  end

  test "a code HiCoach pays for, then all the student paid goes back: the coach keeps only HiCoach's part" do
    story do
      code = PromoCode.create!(code: "SUMMER", percent_off: 50)
      taught(promo_code: code)
      both = books_agree(t("2026-12-17 12:30"))["pending_cents"]
      assert_equal fee_taken, both, "the coach gets the full price less the fee"
      assert_equal [ "S$40 charged to Sarah's card", "Sarah used HiCoach's code SUMMER: S$40 off. HiCoach paid you S$38.56 for it." ],
                   coach_lesson["payment"].values_at("line", "note")
      assert_equal "S$40 charged to your card", student_payment
      decide(disagree, "refunded-60")
      CardRefundsJob.perform_now
      assert_equal both - 4000, books_agree(t("2026-12-17 14:00"))["pending_cents"]
      assert_equal "S$40 charged to your card, S$40 is going back", student_payment
      assert_equal fee - 4000, hicoach_keeps(@airwallex), "HiCoach paid its code's S$40"
    end
  end

  # M200: the card is charged just after midnight, and the money is December's wherever a month or a year is shown.
  test "a lesson from 11:00 pm to midnight on 31 December counts in December everywhere, and what goes back in January in January" do
    story do
      give_card(sarah)
      @lesson = teach_another(t("2026-12-31 23:00"))
      assert_equal 2027, CoachEarning.sole.earned_at.in_time_zone.year
      wallet = books_agree(t("2027-01-01 09:00"))
      assert_equal [ fee_taken, "2026-12-31" ], [ wallet["pending_cents"], wallet["earnings"].sole["dated_on"] ]
      home = coach_reads("home")["month"]
      assert_equal [ 0, fee_taken ], home.values_at("earned_cents", "best_month_cents")
      assert_equal [ [ [ PRICE, fee, fee_taken ], [ 0, 0, 0 ] ], fee_taken ],
                   [ [ 2026, 2027 ].map { statement(_1).then { |s| [ s.paid, s.fee, s.received ] } }, statement(2026).months.last.received ]
      december, january = %w[2026-12 2027-01].map { Coach::MoneyPage.new(coach, period: _1, now: Time.current).call }
      assert_equal [ Copy.money(fee_taken), "S$0" ], [ december, january ].map { _1[:headline][:line] }
      assert_equal [ [ fee_taken ], [] ], [ december, january ].map { |month| month[:top_students][:earnings][:rows].map { _1[:cents] } }

      travel_to t("2027-01-02 10:00")
      dispute(LOST)
      books_agree(t("2027-01-02 11:00"))
      assert_equal [ fee_taken, -PRICE ], [ 2026, 2027 ].map { statement(_1).received }
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  { "by card" => nil, "with a package's credit" => "per_lesson" }.each do |how, payout|
    test "a lesson on 1 January cancelled late on 31 December, paid #{how}: the charge counts in December everywhere" do
      story do
        travel_to t("2026-12-10 10:00")
        give_card(sarah)
        if payout
          package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: payout)
          Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current).call
        end
        travel_to t("2026-12-29 10:00")
        @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2027-01-01 10:00"), ends_at: t("2027-01-01 11:00"))
        CardHoldsJob.perform_now
        travel_to t("2026-12-31 20:00")
        Lessons::CancelByStudent.new(sarah, @lesson, scope: "this_lesson", now: Time.current).call
        CardChargesJob.perform_now

        earned = payout ? 9151 : fee_taken
        [ "2026-12-31 21:00", "2027-01-01 09:00", "2027-01-05 09:00" ].each do |at|
          wallet = books_agree(t(at))
          assert_equal [ earned, "2026-12-31" ], wallet["earnings"].sole.values_at("amount_cents", "dated_on"), at
          assert_equal earned, statement(2026).months.last.received, at
        end
        assert_equal 0, statement(2027).received
      end
    end
  end

  test "a December lesson that goes back in January: each year's statement keeps what happened in it" do
    story do
      give_card(sarah)
      travel_to t("2026-12-25 08:45")
      start = t("2026-12-31 10:00")
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: start, ends_at: start + 1.hour)
      settle(@lesson.ends_at)
      books_agree(t("2026-12-31 23:00"))
      travel_to t("2027-01-05 10:00")
      dispute(LOST)
      books_agree(t("2027-01-05 11:00"))
      assert_equal [ [ PRICE, fee, fee_taken ], [ -PRICE, 0, -PRICE ] ], [ 2026, 2027 ].map { statement(_1).then { |s| [ s.paid, s.fee, s.received ] } }
      assert_equal fee, hicoach_keeps(@airwallex)
    end
  end

  private

  def story
    with_payments do |airwallex|
      @airwallex = airwallex
      @staff = staff_read(t("2026-12-10 09:00"))
      # As booking with Daniel for the first time makes Sarah his student.
      CoachStudent.find_or_create_by!(coach_profile: coach, payer: sarah, learner: learners(:sarah_koh)) { _1.joined_on = Date.new(2026, 12, 1) }
      yield
    end
  end

  def in_wallet(at) = books_agree(at).values_at("available_cents", "pending_cents").sum

  # The dispute's sum on staff's page, with what is said beside it.
  def staff_read_of_dispute(table = "Disputes that are over")
    get "/admin/disputes"
    css_select("[aria-label='#{table}'] td").map { _1.text.squish }.find { _1.start_with?("S$") }
  end

  # What Disagreements says of the refund that didn't go through, and whether it has the button.
  def staff_read_of_refund
    get "/admin/disagreements"
    card = css_select(".admin-card").find { _1.text.include?("to Sarah Koh's card") }
    [ card.at_css(".admin-note")&.text&.squish, card.css("button").any? { _1.text == "Send it again" } ]
  end

  def due(sum) = "The bank has finished, and the #{sum} is still Sarah's. Send it now."

  # What Daniel gets for the S$80 lesson, as recorded, and what HiCoach keeps of it.
  def fee_taken = Fees.now.coach_receives_cents(PRICE)
  def fee = PRICE - fee_taken

  def taught(**attributes)
    give_card(sarah) unless sarah.usable_card(Credits.today(Time.current))
    travel_to t("2026-12-12 08:45")
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t(START), ends_at: t(START) + 1.hour, **attributes)
    settle(@lesson.ends_at)
    travel_to t("2026-12-17 12:00")
  end

  # Airwallex's card screen took the S$80 five days before the lesson, where it was only to hold it.
  def taken_early
    travel_to t("2026-12-12 08:45")
    give_card(sarah)
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t(START), ends_at: t(START) + 1.hour)
    intent = Payments::Approval.new(@lesson, sarah, now: Time.current).start.fetch(:intent_id)
    @airwallex.approve(intent)
    @airwallex.intent_becomes(intent, "SUCCEEDED")
    @airwallex.captured << [ intent, PRICE ]
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call
    staff_read(t("2026-12-14 09:00"))
  end

  def teach_another(starts_at)
    travel_to starts_at - 1.day
    another = create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour)
    settle(another.ends_at)
    another
  end

  # The card's hold is lost on the way and the card is declined when the lesson ends.
  def declined
    book
    CardPayment.where(lesson: @lesson).find_each { @airwallex.intent_becomes(_1.intent_id, "CANCELLED") }
    @airwallex.decline_with = "insufficient_funds"
    settle(@lesson.ends_at)
    travel_to t("2026-12-17 12:00")
  end

  def package_used_once(payout)
    travel_to t("2026-12-10 10:00")
    give_card(sarah)
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: payout)
    Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current, auto_renew: true).call
    taught
  end

  def disagree
    travel_to(t("2026-12-17 12:15")) { Disagreements::Write.new(lesson, user: sarah, side: "student", text: "It rained.", now: Time.current).call }
  end

  def decide(disagreement, choice, at: t("2026-12-17 12:45"))
    travel_to at
    assert_includes Disagreements::Decide.choices(disagreement.reload, now: Time.current).map(&:last), choice
    Disagreements::Decide.new(disagreement, choice: choice, decision: "Decided.", by: @staff, now: Time.current).call
  end

  # The bank's word about the first payment: the lesson's, or the package's.
  def dispute((stage, status), cents = @airwallex.captured.first.last, id: "dispute")
    @airwallex.dispute_becomes(id, intent_id: @airwallex.captured.first.first, stage: stage, status: status, amount_cents: cents)
    Payments::Chargeback.new(id, now: Time.current).call
  end

  def refund_in_web_app(cents, state: "ACCEPTED") = @airwallex.refund_in_web_app(@airwallex.captured.first.first, cents, state: state)

  # What staff read after "Record the refund": they tick all the refunds listed, or those with these ids.
  def record_refund(id = "dispute", tick: nil)
    page = "/admin/disputes/#{CardDispute.find_by!(airwallex_id: id).id}"
    get "#{page}/refunds"
    unless response.redirect?
      assert_response :ok
      post "#{page}/record_refund", params: { refund_ids: tick || css_select("input[name='refund_ids[]']").map { _1["value"] } }
    end
    (flash[:notice] || flash[:alert]).tap { follow_redirect! }
  end

  def withdraw_and_send
    travel_to(t("2026-12-19 12:00")) { Coach::Withdraw.new(coach, now: Time.current).call }
    books_agree(t("2026-12-19 12:01"))
    send_payouts(t("2026-12-20 09:00"))
    books_agree(t("2026-12-20 09:05"))
  end

  def send_payouts(at)
    staff_read(at)
    Payouts::Approve.new(staff: @staff, now: at).call
    perform_enqueued_jobs(only: SendPayoutJob)
  end

  def fail_payout
    @airwallex.payout_becomes(@airwallex.payouts.keys.last, "FAILED", failure_reason: "Invalid account")
    Payouts::Sync.new(Payout.last, now: Time.current).call
  end

  def statement(year) = Coach::IncomeStatement.new(coach, year: year, now: Time.current)
  # The coach reads on the lesson's page and in the wallet why the S$40 doesn't come back.
  def assert_won_and_stays_off
    assert_equal "The dispute is won. S$40 stays off your wallet, because Sarah already has it back from HiCoach.", coach_lesson.dig("payment", "note")
    assert_includes coach_reads("wallet")["earnings"].map { _1.values_at("title", "amount_cents") }, [ "Dispute won, already refunded, Sarah Koh", -4000 ]
  end

  def coach_lesson = coach_reads("lessons/#{@lesson.id}")

  def student_reads(path)
    get "/api/v1/student/#{path}", headers: auth(:sarah_koh)
    assert_response :ok
    response.parsed_body
  end

  def student_lesson = student_reads("lessons/#{@lesson.id}")
  def paid_as_staff_read = Admin::Students::Page.new(sarah, now: Time.current).then { |page| page.paid_line(page.past.find(@lesson.id)) }
  def student_payment = student_lesson["rows"].find { _1["label"] == "Payment" }["value"]
  def renewals = student_reads("packages")["coaches"].flat_map { _1["packages"] }
  def home_page = Student::Home.new(sarah, now: Time.current).renewals(coach).map(&:line).join(" ")

  # What Daniel's phone was told.
  def notices = Notification.where(user: users(:daniel)).order(:created_at).filter_map { Push::Words.new(_1).message&.body }
end
