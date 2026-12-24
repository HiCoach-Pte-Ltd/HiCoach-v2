require "test_helper"

# A lesson link that leaves the place to the student (spec, "Money taken early"): Airwallex took the money for the place she
# picked, and she then picks another with another distance charge. Accepting takes one press, the money pays its part of the
# lesson, the card pays the rest, and every cent is the coach's, HiCoach's fee or on staff's Unpaid page.
# Daniel's hour is S$80, with S$10 for a place 5 km or more away and S$30 from 10 km. Sat 12 Dec 2026, 8:45 am.
class LinkPlaceAfterPaymentTest < ActionDispatch::IntegrationTest
  NEAR = 3_000
  FAR = 7_200
  FURTHER = 12_000
  HELD = "is held on your card when you accept. It is charged when the lesson ends.".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.find_or_create_by!(coach_profile: daniel, payer: sarah, learner: learners(:sarah_koh)) { _1.joined_on = Date.new(2026, 9, 1) }
    give_card(sarah)
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    daniel.update!(trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_tiers: [ { "km" => 5, "cents" => 1000 }, { "km" => 10, "cents" => 3000 } ])
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def now = Time.current
  def lesson = Lesson.find(@made.first_lesson.id)
  def link = LessonLink.find(@made.id)
  def page = LessonLinks::Page.new(link, sarah, now: now)
  def coach_gets(*card_sums) = card_sums.sum { lesson.fee.coach_receives_cents(_1) }

  # A link for a new student, or for Sarah who is one of Daniel's.
  def make(for_sarah: false, repeats: false, minutes: 60)
    student = for_sarah ? { learner_id: learners(:sarah_koh).id, payer_id: sarah.id } : { new: true }
    params = { student: student, starts_at: t("2026-12-17 10:00").iso8601, duration_minutes: minutes, repeats: repeats, place_chosen_by: "student",
               court_booker: "student", title: "First lesson" }
    @made = LessonLinks::Create.new(daniel, ActionController::Parameters.new(params), now: now).call
  end

  def pick(metres, user = sarah)
    with_places do
      with_trips do |trips|
        trips.default = metres
        LessonLinks::ChoosePlace.new(link, user, now: now, ticket: Places::Ticket.for(Places.suggest("kallang tennis").first)).call
      end
    end
  end

  # Sarah approves the payment with her bank, and Airwallex takes the money.
  def paid_early
    intent = Payments::Approval.new(lesson, sarah, now: now).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    travel 1.minute
  end

  def accept(shown: page.shown_cents)
    with_places { LessonLinks::Confirm.new(link, sarah, now: now, learner_name: "Sarah Koh", shown_cents: shown).call.status }
  end

  def finish
    travel_to lesson.ends_at + 5.minutes
    [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
    assert_equal "completed", lesson.status
  end

  def own_credit(minutes)
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: minutes, added_at: now, expires_on: "2027-06-30")
  end

  def own_left = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: now).minutes
  def paid_by_card = CardPayment.where(lesson: lesson).where.not(charged_cents: nil).sum(:charged_cents)
  def earned = daniel.coach_earnings.where(lesson: lesson).sum(:amount_cents)
  def left_over = LeftOverPayment.order(:created_at).pluck(:amount_cents, :why)

  # The student's card paid the lesson's price and what goes back or is on staff's page, and nothing else. Of the price, sums are the
  # parts paid at once: each brings Daniel what such a payment does, and HiCoach its fee on it.
  def assert_every_cent(*sums, left: 0)
    assert_equal lesson.price_cents + lesson.surcharge_cents, sums.sum
    assert_equal [ sums.sum + left, coach_gets(*sums), left ], [ paid_by_card, earned, left_over.sum(&:first) ]
    assert_equal sums.sum { _1 - lesson.fee.coach_receives_cents(_1) }, paid_by_card - earned - left_over.sum(&:first)
  end

  # A distance charge for an earlier place goes back to the card, once, and isn't on staff's page.
  def assert_goes_back(cents)
    paid = LeftOverPayment.find_by!(why: LeftOverPayment::OTHER_PLACE).card_payment
    assert_not_includes LeftOverPayment.open.pluck(:why), LeftOverPayment::OTHER_PLACE
    # The stand-in bank gives back only what it knows it took.
    @bank.captured << [ paid.intent_id, paid.charged_cents ]
    2.times { CardRefundsJob.perform_now }
    assert_equal [ [ paid.intent_id, cents ] ], @bank.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
  end

  # What the card is still asked for: nothing while the money pays for all of it.
  def more_to_pay = page.paying_card ? page.shown_cents : 0
  def spoken = page.payment_line.sub(" This test site only takes test cards.", "").sub(/ Free to cancel until .+\z/, "")

  test "a place further away: the S$80 pays for the hour, the card pays the distance charge, in one press" do
    { FAR => [ 1000, "S$10" ], FURTHER => [ 3000, "S$30" ] }.each do |metres, (charge, money)|
      [ false, true ].each do |for_sarah|
        ActiveRecord::Base.transaction do
          travel_to t("2026-12-12 08:45")
          make(for_sarah: for_sarah)
          pick NEAR
          paid_early
          pick metres
          assert_equal [ "S$80 was already taken from your card. It pays for part of this lesson once you accept. #{money} #{HELD}", charge ],
                       [ spoken, page.shown_cents ]
          assert page.paying_card

          assert_equal :confirmed, accept
          assert_equal [ [ "credited", 8000 ], [ "held", charge ] ], CardPayment.where(lesson: lesson).order(:created_at).pluck(:status, :amount_cents)
          assert_equal 60, lesson.reserved_credit_minutes
          said = Student::LessonPage.new(lesson, sarah, now: now).intro
          assert_includes said, "S$80 was taken from your card. It is 1 h of credit with Daniel now, and pays for part of this lesson."
          assert_includes said, "#{money} is held on your card, not taken."

          finish
          assert_every_cent 8000, charge
          assert_equal [ "Coach's earning", "Coach's earning from credit", "Coach's earning in all" ],
                       Admin::LessonMoney.new(lesson).lines.map(&:label).grep(/earning/).sort, "no package is behind this credit"
          assert_equal "1 credit used, 0 left, #{money} charged to your card", Student::LessonPage.new(lesson, sarah, now: now).payment_line
          raise ActiveRecord::Rollback
        end
      end
    end
  end

  test "money with a S$10 distance charge in it, then a place further away: the S$10 goes back to the card, and Sarah reads so" do
    make
    pick FAR
    paid_early
    pick FURTHER
    assert_equal "S$90 was already taken from your card. S$80 of it pays for part of this lesson once you accept, and " \
                 "the S$10 distance charge in it goes back to the card. S$30 #{HELD}", spoken
    assert_equal :confirmed, accept
    assert_equal [ [ 1000, LeftOverPayment::OTHER_PLACE ] ], left_over
    assert_includes Student::LessonPage.new(lesson, sarah, now: now).intro,
                    "S$90 was taken from your card. S$80 of it is 1 h of credit with Daniel now, and pays for part of this lesson. The S$10 distance charge in it goes back to the card."
    finish
    assert_every_cent 8000, 3000, left: 1000
    assert_goes_back 1000
    assert_equal "1 credit used, 0 left, S$30 charged to your card", Student::LessonPage.new(lesson, sarah, now: now).payment_line
  end

  # The place changes a second time while the bank asks about the S$30, and the lesson is over and owed for when that comes.
  test "both kinds of rest in one lesson: S$10 for an earlier place, and S$20 more than was owed in the end" do
    make
    pick FAR
    paid_early
    pick FURTHER
    assert_equal :confirmed, accept
    first, rest = CardPayment.where(lesson: lesson).order(:created_at).to_a
    Payments::ReleaseHold.new(rest, now: now).call
    travel 1.minute
    @bank.needs_action = true
    asked = Payments::PlaceHold.new(lesson, now: now).call
    assert_equal [ "needs_action", 3000 ], asked.values_at(:status, :amount_cents)
    lesson.update!(surcharge_cents: 1000, surcharge_km: 7)
    travel_to lesson.ends_at + 5.minutes
    CardChargesJob.perform_now
    assert_equal 1000, lesson.unpaid_charge.amount_cents

    @bank.intent_becomes(asked.intent_id, "SUCCEEDED")
    2.times { Payments::Sync.new(asked.reload, now: now).call }
    assert_equal [ [ first.id, 1000, LeftOverPayment::OTHER_PLACE ], [ asked.id, 2000, LeftOverPayment::OWED_LESS ] ],
                 LeftOverPayment.order(:created_at).pluck(:card_payment_id, :amount_cents, :why)
    assert lesson.unpaid_charge.paid?
    assert_every_cent 8000, 1000, left: 3000
    assert_goes_back 1000
    assert_equal [ LeftOverPayment::OWED_LESS ], LeftOverPayment.open.pluck(:why)
  end

  test "money with a S$10 distance charge in it, then a place near by: it pays for the lesson, and the S$10 goes back" do
    make
    pick FAR
    paid_early
    pick NEAR
    assert_equal "S$90 was already taken from your card. It pays for this lesson once you accept. The S$10 distance charge in it goes back to the card after the lesson.", spoken
    assert_nil page.paying_card
    assert_equal :confirmed, accept
    assert_includes Student::LessonPage.new(lesson, sarah, now: now).intro,
                    "S$90 was already taken from your card. It pays for this lesson, and nothing more is taken. The S$10 distance charge in it goes back to the card after the lesson."
    finish
    assert_equal [ [ 1000, LeftOverPayment::OTHER_PLACE ] ], left_over
    assert_every_cent 8000, left: 1000
    assert_goes_back 1000
    assert_equal "S$90 charged to your card, S$10 is going back", Student::LessonPage.new(lesson, sarah, now: now).payment_line
    coach = Coach::LessonDetails.new(lesson.coach_profile, Lesson.find(lesson.id), now: now).call[:payment].to_s
    assert_includes coach, "S$10 is going back to Sarah's card."
  end

  test "her bank is asked about the money first: the S$10 for the earlier place could go back twice, so staff settle it" do
    make
    pick FAR
    paid_early
    pick NEAR
    assert_equal :confirmed, accept
    paid = CardPayment.find_by!(lesson: lesson)
    @bank.dispute_becomes("dst_1", intent_id: paid.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 9000)
    Payments::Chargeback.new("dst_1", now: now).call
    assert_includes Student::LessonPage.new(lesson, sarah, now: now).intro, "HiCoach is asked to settle the S$10 distance charge in it."
    finish
    2.times { CardRefundsJob.perform_now }
    assert_equal [ [ LeftOverPayment::OTHER_PLACE ], 0 ], [ LeftOverPayment.open.pluck(:why), CardRefund.count ]
  end

  test "money beside Sarah's own credit: both pay their part, and the card the distance charge" do
    own_credit 30
    make
    pick NEAR
    paid_early
    pick FAR
    assert_equal "This lesson uses 30 min of your credit with Daniel. S$40 was already taken from your card. It pays for part of this lesson once you accept. S$10 #{HELD}", spoken
    assert_equal :confirmed, accept
    assert_equal [ 60, [] ], [ lesson.reserved_credit_minutes, left_over ]
    finish
    assert_equal [ 5000, 0 ], [ paid_by_card, own_left ]
  end

  # taken: the place whose money was taken beside Sarah's 30 min. then: the place she picks after it. more: what her card
  # still pays. sums: the parts Daniel is paid for. left: what goes back to it.
  test "beside Sarah's own 30 min, then another place: a distance charge no longer due goes back, never credit, and she pays no more than the lesson costs" do
    [ { taken: FURTHER, cents: 7000, then: FAR, more: 0, sums: [ 5000 ], left: 2000 },
      { taken: FURTHER, cents: 7000, then: NEAR, more: 0, sums: [ 4000 ], left: 3000 },
      { taken: FAR, cents: 5000, then: NEAR, more: 0, sums: [ 4000 ], left: 1000 },
      { taken: FAR, cents: 5000, then: FURTHER, more: 3000, sums: [ 4000, 3000 ], left: 1000 },
      { taken: NEAR, cents: 4000, then: FURTHER, more: 3000, sums: [ 4000, 3000 ], left: 0 } ].each do |one|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        own_credit 30
        make
        pick one[:taken]
        paid_early
        assert_equal one[:cents], paid_by_card
        pick one[:then]
        before = spoken
        assert_equal one[:more], more_to_pay, one
        assert_includes before, "This lesson uses 30 min of your credit with Daniel."
        assert_equal one[:left].positive?, before.include?("he #{Copy.money(one[:left])} distance charge in it goes back to the card"), before
        assert_equal :confirmed, accept
        booked = Student::LessonPage.new(lesson, sarah, now: now).intro
        assert_equal one[:left].positive?, booked.include?("he #{Copy.money(one[:left])} distance charge in it goes back to the card"), booked

        finish
        assert_equal [ one[:sums].sum + one[:left], coach_gets(*one[:sums]), 0 ], [ paid_by_card, earned, own_left ], one
        assert_equal [ [ one[:left], LeftOverPayment::OTHER_PLACE ] ].select { _1.first.positive? }, left_over, one
        assert_equal [ one[:left], 0 ], [ CardRefund.sum(:amount_cents), LeftOverPayment.open.count ], one
        raise ActiveRecord::Rollback
      end
    end
  end

  test "her own credit has changed since the money was taken: more of it isn't used for this lesson, and less is made up by the money" do
    own_credit 30
    make
    pick FURTHER
    paid_early
    own_credit 30
    pick FAR
    assert_equal 0, more_to_pay
    ActiveRecord::Base.transaction do
      assert_equal :confirmed, accept
      finish
      assert_equal [ 7000, coach_gets(5000), 30, [ [ 2000, LeftOverPayment::OTHER_PLACE ] ] ], [ paid_by_card, earned, own_left, left_over ]
      raise ActiveRecord::Rollback
    end

    travel_to t("2026-12-12 08:50")
    # 15 min is left: 45 min at S$80 an hour and S$10 is the S$70 that was taken.
    CreditBatch.where(payer: sarah, source: "waiver").order(:id).then { |all| all.last.destroy!; all.first.update!(minutes: 15) }
    assert_includes spoken, "This lesson uses 15 min of your credit with Daniel. S$70 was already taken from your card. It pays for the rest once you accept."
    assert_no_match(/asked to settle/, spoken)
    assert_equal :confirmed, accept
    assert_no_match(/asked to settle/, Student::LessonPage.new(lesson, sarah, now: now).intro)
    finish
    assert_equal [ 7000, coach_gets(7000), 0, [] ], [ paid_by_card, earned, own_left, left_over ]
  end

  # S$80 was taken for the hour. Beside the 30 min she got since, a place with S$40 for distance costs her card S$80 too:
  # by chance what was taken, which pays for the hour and not for the distance.
  test "a place whose card part is by chance what was taken: the page says what the card still pays, and that is what is held" do
    daniel.update!(surcharge_tiers: [ { "km" => 5, "cents" => 4000 } ])
    [ false, true ].each do |repeats|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        make(for_sarah: repeats, repeats: repeats)
        pick NEAR
        paid_early
        own_credit 30
        pick FAR
        assert_equal 4000, page.shown_cents
        assert_match(/S\$80 was already taken from your card\. It becomes credit with Daniel once you accept\. S\$40 (for the first lesson )?is held on your card/, spoken)
        assert_equal :confirmed, accept
        CardHoldsJob.perform_now
        assert_equal [ [ "credited", 8000 ], [ "held", 4000 ] ], CardPayment.where(lesson: lesson).order(:created_at).pluck(:status, :amount_cents)
        unless repeats
          finish
          assert_equal [ 12_000, [] ], [ paid_by_card, left_over ]
          # The lesson used the 30 min she got since, which runs out first, and half of the S$80: Daniel gets the other
          # half's when that is used.
          assert_equal [ [ "taken_early", 30 ] ], CreditBatch.where(payer: sarah).select { _1.left_minutes.positive? }.map { [ _1.source, _1.left_minutes ] }
          assert_equal coach_gets(8000) / 2 + coach_gets(4000), earned
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "a price that doesn't halve to the cent, beside 30 min of credit: no cent is left over" do
    daniel.coach_sports.find_by!(sport: sports(:tennis)).update!(hourly_rate_cents: 9999)
    own_credit 30
    make
    pick NEAR
    paid_early
    pick FAR
    assert_equal :confirmed, accept
    finish
    assert_equal [ 6000, coach_gets(5000, 1000), 0, [] ], [ paid_by_card, earned, own_left, left_over ]
  end

  # No link can have a code yet: the lesson is given one, as a booking has.
  test "with a promo code: what the card paid after the code pays for the whole hour" do
    [ nil, daniel ].each do |whose|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        make
        lesson.update!(promo_code: PromoCode.create!(code: "HALF", coach_profile: whose, percent_off: 50))
        pick NEAR
        paid_early
        pick FAR
        assert_equal "S$40 was already taken from your card. It pays for part of this lesson once you accept. S$10 #{HELD}", spoken
        assert_equal :confirmed, accept
        finish
        assert_equal [ 5000, [] ], [ paid_by_card, left_over ]
        # HiCoach makes up what its own code took off.
        hour = whose ? coach_gets(4000) : coach_gets(8000)
        assert_equal hour + coach_gets(1000), earned
        raise ActiveRecord::Rollback
      end
    end
  end

  test "a weekly lesson: the money pays for part of the first one" do
    make(for_sarah: true, repeats: true)
    pick NEAR
    paid_early
    pick FAR
    assert_match(/\AS\$80 was already taken from your card\. It pays for part of the first lesson once you accept\. S\$10 for the first lesson is held on your card when you accept\. Each later lesson's price/, spoken)
    assert_equal :confirmed, accept
    assert_equal [ "confirmed", 60, [] ], [ lesson.status, lesson.reserved_credit_minutes, left_over ]
  end

  test "Sarah picks a place further away and then declines, or the link runs out: all of the S$80 is 1 h of credit" do
    [ -> { LessonLinks::Decline.new(link, sarah, now: now).call }, -> { travel_to(lesson.ends_at + 1.minute); LessonLinks::Expire.new(now: now).call } ].each do |close|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        make
        pick NEAR
        paid_early
        pick FURTHER
        assert_includes page.decline_line, "The S$80 already taken from the card comes back as 1 h of credit."
        close.call
        assert_equal [ 60, [] ], [ CreditBatch.find_by!(payer: sarah, source: "taken_early").minutes, left_over ]
        assert_includes page.intro, "The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel."
        raise ActiveRecord::Rollback
      end
    end
  end

  test "the card says no to the rest: nothing is booked, the page says the S$80 is credit, and the next press books" do
    make
    pick NEAR
    paid_early
    pick FAR
    @bank.decline_with = "insufficient_funds"
    assert_equal "card_declined", assert_raises(Requests::Refused) { accept }.code
    assert_equal "waiting_for_student", lesson.status
    @bank.decline_with = nil
    travel 1.minute
    assert_equal "This lesson uses 1 h of your credit with Daniel. S$80 was taken from your card. It is 1 h of credit with Daniel now. S$10 #{HELD}", spoken
    assert_equal :confirmed, accept
    finish
    assert_every_cent 8000, 1000
  end

  test "the price changed under her: only a place she hasn't seen the price of asks her to look again, and nothing is taken or moved" do
    make
    pick NEAR
    paid_early
    seen = page.shown_cents
    pick FAR
    assert_equal "link_price_changed", assert_raises(Requests::Refused) { accept(shown: seen) }.code
    assert_equal [ [ "held", 8000 ] ], CardPayment.where(lesson: lesson).pluck(:status, :charged_cents)
    assert_equal 0, CreditBatch.where(source: "taken_early").count
    assert_equal :confirmed, accept
  end

  test "the web page and the app say it before Accept, and one press books it" do
    make
    pick NEAR
    paid_early
    pick FAR
    sarah.update!(password: "correct-horse")
    path = "/l/#{@made.display_code}"
    line = /\AS\$80 was already taken from your card\. It pays for part of this lesson once you accept\. S\$10 is held on your card when you accept\./
    get "/api/v1/student/lesson_links/#{@made.display_code}", headers: auth(:sarah_koh)
    assert_match line, response.parsed_body["payment_line"]
    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: path }
    get path
    assert_select ".web-money", line
    assert_select "input[name=shown_cents][value='1000']"
    with_places { post "#{path}/confirm", params: { learner_name: "Sarah Koh", shown_cents: "1000" } }
    assert_equal "confirmed", lesson.status
  end
end
