require "test_helper"

# A lesson link that leaves the place to the student (spec, "Money taken early"): Airwallex took the money for the place she
# picked, and she then picks another with another distance charge. Accepting takes one press, the money pays its part of the
# lesson, the card pays the rest, and every cent is the coach's, HiCoach's fee or on staff's Unpaid page.
# Or the coach moves it: whoever paid keeps the price, and anyone else pays for the place there is now, unless the coach says
# not to charge the distance.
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

  # --- Daniel moves the lesson himself, on a link anybody can accept (M242) ---------------------------------------------

  def lisa = users(:lisa)
  def lisas = LessonLinks::Page.new(link, lisa, now: now)
  def farrer = Place.find_or_create_by!(google_place_id: "ChIJfarrer02", address: "Rutland Rd, Singapore")
  def moved_to(place, name) = ActionController::Parameters.new(location_name: name, place_id: place.id, scope: "this_lesson")

  # What the edit sheet says first, then the move. charge: the coach's answer, nil when the app sends none. meanwhile: what
  # happens between the two.
  def daniel_moves(metres, name = "Farrer Park Tennis Centre", charge: nil, meanwhile: nil)
    with_places do
      with_trips do |trips|
        trips.default = metres
        params = moved_to(farrer, name)
        @said = Lessons::EditDetails.new(daniel, lesson, params, now: now).place_charge
        meanwhile&.call
        params.merge!(shown: { place_charge: @said[:seen] })
        params[:charge_distance] = charge unless charge.nil?
        Lessons::EditDetails.new(daniel, lesson, params, now: now).call
        @said[:line]
      end
    end
  end

  def choice = @said[:choice]

  def lisa_accepts(shown: lisas.shown_cents)
    with_places { LessonLinks::Confirm.new(link, lisa, now: now, learner_name: "Lisa Moh", shown_cents: shown).call.status }
  end

  def price(page) = page.rows.to_h.fetch("Price")

  test "Daniel moves a link further away while Sarah's S$80 waits: Lisa reads S$110 and pays it, and Daniel gets S$105.04" do
    make
    paid_early
    give_card(lisa)
    seen = lisas.shown_cents
    assert_equal "This place has a S$30 distance charge. When you save, the lesson link shows the new price.", daniel_moves(FURTHER)
    assert_equal [ 3000, 10 ], [ lesson.surcharge_cents, lesson.surcharge_km ]
    assert_equal [ 11_000, 10_504 ], Coach::LessonMoney.for(lesson, now: now).values_at(:card_cents, :coach_receives_cents)

    assert_equal [ "S$110", 11_000 ], [ price(lisas), lisas.shown_cents ]
    assert_match(/S\$80 for the lesson and a S\$30 distance charge, because the place is 10 km or more/, lisas.surcharge_line)
    assert_equal "link_price_changed", assert_raises(Requests::Refused) { lisa_accepts(shown: seen) }.code
    assert_equal :confirmed, lisa_accepts
    finish

    assert_equal [ 3000, 11_000, 10_504 ], [ lesson.surcharge_cents, CardPayment.find_by!(lesson: lesson, payer: lisa).charged_cents, earned ]
    assert_equal [ [ 60, 60 ] ], CreditBatch.where(payer: sarah, source: "taken_early").map { [ _1.minutes, _1.left_minutes ] }
    assert_empty left_over
  end

  test "Sarah, who paid, reads S$80 on the same link, accepts it and nothing more is taken" do
    make
    paid_early
    daniel_moves(FURTHER)
    assert_equal [ "S$80", nil, 0 ], [ price(page), page.surcharge_line, more_to_pay ]
    assert_equal "S$80 was already taken from your card. It pays for this lesson once you accept.", spoken
    assert_equal :confirmed, accept
    assert_equal [ 0, nil ], [ lesson.surcharge_cents, lesson.surcharge_km ]
    finish
    assert_every_cent 8000
  end

  test "moved twice: Lisa pays for the last place, and Sarah still what she had agreed" do
    { "Lisa" => -> { [ price(lisas), lisa_accepts, "S$90" ] }, "Sarah" => -> { [ price(page), accept, "S$80" ] } }.each_value do |accepts|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        give_card(lisa)
        make
        paid_early
        daniel_moves(FURTHER)
        assert_equal "This place has a S$10 distance charge. It was S$30. When you save, the lesson link shows the new price.", daniel_moves(FAR, "Farrer Park, court 2")
        read, status, right = accepts.call
        assert_equal [ right, :confirmed ], [ read, status ]
        finish
        assert_equal right, Copy.money(CardPayment.where(lesson: lesson, status: "charged").sole.charged_cents)
        raise ActiveRecord::Rollback
      end
    end
  end

  test "moved nearer: Lisa pays S$80; Sarah's S$110 pays for the lesson as she had agreed it, and she reads why" do
    [ true, false ].each do |by_lisa|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        give_card(lisa)
        make
        pick FURTHER
        paid_early
        assert_equal "There is no distance charge any more. It was S$30. When you save, the lesson link shows the new price.", daniel_moves(NEAR)
        if by_lisa
          assert_equal [ "S$80", nil, :confirmed ], [ price(lisas), lisas.surcharge_line, lisa_accepts ]
          finish
          assert_equal [ 8000, coach_gets(8000) ], [ CardPayment.find_by!(lesson: lesson, payer: lisa).charged_cents, earned ]
          assert_equal [ [ 3000, LeftOverPayment::OTHER_PLACE ] ], left_over
          assert_goes_back 3000
        else
          assert_equal "S$110", price(page)
          assert_equal "The price is S$80 for the lesson and a S$30 distance charge, as it was when your card paid: the place changed since. It isn't charged if the lesson is cancelled.", page.surcharge_line
          assert_equal :confirmed, accept
          finish
          assert_every_cent 11_000
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "Daniel moves it, and then Sarah picks a place herself: she pays what that place costs, as before" do
    make
    pick NEAR
    paid_early
    daniel_moves(FURTHER)
    assert_equal "S$80", price(page)
    pick FAR
    assert_equal [ "S$90", 1000 ], [ price(page), page.shown_cents ]
    assert_equal :confirmed, accept
    finish
    assert_every_cent 8000, 1000
  end

  test "Sarah had picked a S$10 place after paying, and Daniel moves it to one with S$30: the card pays the S$10, also when it said no first" do
    make
    pick NEAR
    paid_early
    pick FAR
    daniel_moves(FURTHER)
    assert_equal [ "S$90", 1000 ], [ price(page), page.shown_cents ]
    @bank.decline_with = "insufficient_funds"
    assert_equal "card_declined", assert_raises(Requests::Refused) { accept }.code
    @bank.decline_with = nil
    travel 1.minute
    assert_equal [ "S$90", 1000, 3000 ], [ price(page), page.shown_cents, lesson.surcharge_cents ]
    assert_equal :confirmed, accept
    finish
    assert_every_cent 8000, 1000
  end

  test "Lisa's card says no: the link stays at S$110 for her, and Sarah's hour of credit pays for the S$80 she had agreed" do
    make
    paid_early
    give_card(lisa)
    daniel_moves(FURTHER)
    @bank.decline_with = "insufficient_funds"
    assert_equal "card_declined", assert_raises(Requests::Refused) { lisa_accepts }.code
    @bank.decline_with = nil
    assert_equal [ "S$110", "S$80" ], [ price(lisas), price(page) ]
    assert_equal [ 0, :confirmed ], [ page.shown_cents, accept ]
    finish
    assert_every_cent 8000
  end

  test "a weekly link: Lisa reads what the first lesson costs and what each later one does, and Sarah's money pays for the first" do
    { "Lisa" => 11_000, "Sarah" => 8000 }.each do |who, first|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        give_card(lisa)
        make(repeats: true)
        paid_early
        daniel_moves(FURTHER)
        assert_equal [ "S$110 for the first lesson, then S$80 a lesson", "S$80 a lesson" ], [ price(lisas), price(page) ]
        assert_equal :confirmed, who == "Lisa" ? lisa_accepts : accept
        assert_equal who == "Lisa" ? "S$110 for the first lesson, then S$80 a lesson" : "S$80 a lesson", price(who == "Lisa" ? lisas : page)
        finish
        assert_equal first, CardPayment.where(lesson: lesson, status: "charged").sole.charged_cents
        later = lesson.recurring_series.lessons.where(status: "confirmed").order(:starts_at).first
        assert_equal [ 0, 8000 ], [ later.surcharge_cents, Lessons::Payment.new(later, now: now).card_cents ]
        raise ActiveRecord::Rollback
      end
    end
  end

  test "a weekly link whose second lesson alone was moved says what that one costs" do
    make(repeats: true)
    give_card(lisa)
    pick NEAR, lisa
    second = lesson.recurring_series.lessons.order(:starts_at).second
    with_places do
      with_trips do |trips|
        trips.default = FURTHER
        Lessons::EditDetails.new(daniel, second, moved_to(farrer, "Farrer Park Tennis Centre"), now: now).call
      end
    end
    assert_equal [ "S$80 a lesson, S$110 on #{Copy.day(second.starts_at)}", 8000 ], [ price(lisas), lisas.shown_cents ]
    assert_equal :confirmed, lisa_accepts
    assert_equal 11_000, Lessons::Payment.new(second.reload, now: now).card_cents
  end

  # --- Daniel decides whether anyone else pays the new charge (M242) -----------------------------------------------------

  KEEPS_80 = "Someone's card was already charged for this lesson, so they keep their price of S$80.".freeze

  # The same start twice, once accepted by Lisa and once by Sarah, whose card was charged early: what each reads and pays, and
  # what Daniel gets.
  def accepted_by(**expected)
    expected.each do |who, (reads, pays, gets)|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        give_card(lisa)
        yield
        assert_equal [ who, reads, :confirmed ], [ who, *(who == :lisa ? [ price(lisas), lisa_accepts ] : [ price(page), accept ]) ]
        finish
        assert_equal [ who, pays, gets ], [ who, CardPayment.where(lesson: lesson, payer: who == :lisa ? lisa : sarah).sum(:charged_cents), earned ]
        raise ActiveRecord::Rollback
      end
    end
  end

  test "Daniel charges the distance, or his app is too old to ask: Lisa pays S$110 and Sarah, who paid already, S$80" do
    [ true, nil ].each do |answer|
      accepted_by(lisa: [ "S$110", 11_000, 10_504 ], sarah: [ "S$80", 8000, 7612 ]) do
        make
        paid_early
        daniel_moves(FURTHER, charge: answer)
        assert_equal({ label: "Charge S$30 for the distance", line: "This place has a S$30 distance charge.",
                       on_line: "#{KEEPS_80} Anyone else who accepts pays S$110.",
                       off_line: "Everyone pays S$80. There is no travel fee for this lesson." }, choice)
      end
    end
  end

  test "Daniel doesn't charge the distance: the place is the new one, both pay S$80, and he gets S$76.12" do
    accepted_by(lisa: [ "S$80", 8000, 7612 ], sarah: [ "S$80", 8000, 7612 ]) do
      make
      paid_early
      daniel_moves(FURTHER, charge: false)
      assert_equal [ "Farrer Park Tennis Centre", farrer.id, 0 ], [ lesson.location_name, lesson.place_id, lesson.surcharge_cents ]
      assert_equal [ 8000, 7612 ], Coach::LessonMoney.for(lesson, now: now).values_at(:card_cents, :coach_receives_cents)
    end
  end

  test "from S$10 to S$30, not charged: the S$10 stays for everyone" do
    accepted_by(lisa: [ "S$90", 9000, 8576 ], sarah: [ "S$90", 9000, 8576 ]) do
      make
      pick FAR
      paid_early
      daniel_moves(FURTHER, charge: false)
      assert_equal "This place has a S$30 distance charge. It was S$10.", choice[:line]
      assert_equal [ "Someone's card was already charged for this lesson, so they keep their price of S$90. Anyone else who accepts pays S$110.",
                     "Everyone pays S$90: the distance charge stays S$10." ], choice.values_at(:on_line, :off_line)
    end
  end

  test "moved twice: charged S$10 and then not S$30, and the other way round" do
    accepted_by(lisa: [ "S$90", 9000, 8576 ], sarah: [ "S$80", 8000, 7612 ]) do
      make
      paid_early
      daniel_moves(FAR, charge: true)
      daniel_moves(FURTHER, "Farrer Park, court 2", charge: false)
      assert_equal "#{KEEPS_80} Anyone else who accepts pays S$90: the distance charge stays S$10.", choice[:off_line]
    end
    accepted_by(lisa: [ "S$110", 11_000, 10_504 ], sarah: [ "S$80", 8000, 7612 ]) do
      make
      paid_early
      daniel_moves(FAR, charge: false)
      daniel_moves(FURTHER, "Farrer Park, court 2", charge: true)
      assert_equal "This place has a S$30 distance charge.", choice[:line]
    end
  end

  test "from S$30 to S$40: S$120 for Lisa when it is charged, S$110 for both when it isn't" do
    daniel.update!(surcharge_tiers: [ { "km" => 10, "cents" => 3000 }, { "km" => 15, "cents" => 4000 } ])
    { true => [ "S$120", 12_000, 11_468 ], false => [ "S$110", 11_000, 10_504 ] }.each do |answer, lisas_end|
      accepted_by(lisa: lisas_end, sarah: [ "S$110", 11_000, 10_504 ]) do
        make
        pick FURTHER
        paid_early
        daniel_moves(16_000, charge: answer)
        assert_equal "Charge S$40 for the distance", choice[:label]
      end
    end
  end

  test "a weekly link, not charged: every lesson stays S$80" do
    accepted_by(lisa: [ "S$80 a lesson", 8000, 7612 ], sarah: [ "S$80 a lesson", 8000, 7612 ]) do
      make(repeats: true)
      paid_early
      daniel_moves(FURTHER, charge: false)
      assert choice
    end
  end

  test "not charged, and then the student picks another place: it costs what that place costs, for whoever accepts" do
    accepted_by(lisa: [ "S$90", 9000, 8576 ], sarah: [ "S$90", 9000, 7612 + 864 ]) do
      make
      paid_early
      daniel_moves(FURTHER, charge: false)
      pick FAR
    end
  end

  # P57: she reads whose card paid, and nothing of what the bank or staff do with it.
  test "Sarah paid and accepts a moved lesson: nothing of her money is over, for her or for another parent, whatever Daniel chose" do
    [ [ FAR, FURTHER, true, 90 ], [ FAR, FURTHER, false, 90 ], [ FURTHER, NEAR, true, 110 ] ].each do |from, to, answer, sum|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        make
        pick from
        paid_early
        daniel_moves(to, charge: answer)
        accept
        reads = ->(user) { Student::LessonPage.new(lesson, user, now: now).intro }
        assert reads.(sarah).end_with?("S$#{sum} was already taken from your card. It pays for this lesson, and nothing more is taken. You book the court."), reads.(sarah)
        assert reads.(users(:priya)).end_with?("S$#{sum} was already taken from Sarah's card. It pays for this lesson, and nothing more is taken."), reads.(users(:priya))
        finish
        assert_equal [ "S$#{sum} charged to your card", "S$#{sum} charged to Sarah's card" ], [ sarah, users(:priya) ].map { Student::PaymentLine.new(lesson, _1).call }
        assert_empty left_over
        raise ActiveRecord::Rollback
      end
    end
  end

  test "nothing to choose: nobody paid yet, a nearer or equal place, a link for one person, a booked lesson, and an answer is then ignored" do
    { "nobody paid" => [ -> { make }, FURTHER, 3000 ],
      "nearer" => [ -> { make; pick FURTHER; paid_early }, FAR, 1000 ],
      "the same" => [ -> { make; pick FURTHER; paid_early }, FURTHER, 3000 ],
      "for Sarah alone" => [ -> { make(for_sarah: true); paid_early }, FURTHER, 0 ],
      "accepted by Sarah" => [ -> { make; pick NEAR; paid_early; accept }, FURTHER, 0 ],
      "accepted by Lisa" => [ -> { make; pick NEAR; paid_early; lisa_accepts }, FURTHER, 3000 ] }.each do |what, (start, metres, cents)|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        give_card(lisa)
        start.call
        daniel_moves(metres, charge: false)
        assert_equal [ what, nil, cents ], [ what, choice, lesson.surcharge_cents ]
        raise ActiveRecord::Rollback
      end
    end
  end

  # What Daniel read isn't so any more, so nothing is saved: he looks again. An app that doesn't say what it showed is
  # answered as before.
  test "between the look and the save Lisa accepts, or the money comes or goes: nothing is saved, and the next look says how it is" do
    { "Lisa accepts" => [ -> { paid_early }, -> { lisa_accepts }, "This place has a S$30 distance charge. When you save, Lisa is told and pays it by card." ],
      "Sarah accepts" => [ -> { paid_early }, -> { accept }, nil ],
      "Sarah's money becomes credit" => [ -> { paid_early }, -> { Payments::TakenEarly.let_go(CardPayment.find_by!(payer: sarah, lesson: lesson), now: now) },
                                          "This place has a S$30 distance charge. When you save, the lesson link shows the new price." ],
      "Sarah's money comes" => [ -> { }, -> { paid_early }, "This place has a S$30 distance charge. When you save, the lesson link shows the new price." ] }.each do |what, (start, meanwhile, line)|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-12 08:45")
        give_card(lisa)
        make
        pick NEAR
        start.call
        refused = assert_raises(Requests::Refused) { daniel_moves(FURTHER, charge: false, meanwhile: meanwhile) }
        assert_equal [ what, "place_charge_changed", 409 ], [ what, refused.code, refused.http_status ]
        assert_equal [ what, 0, nil ], [ what, lesson.surcharge_cents, (lesson.place_id if lesson.place_id == farrer.id) ]
        daniel_moves(FURTHER, charge: false)
        assert_equal [ what, line ], [ what, @said[:line] ]
        assert_equal what == "Sarah's money comes", choice.present?
        raise ActiveRecord::Rollback
      end
    end
  end

  test "the coach's app: the look says the choice, the save takes the answer, and one that isn't true or false is refused" do
    make
    paid_early
    place = { location_name: "Farrer Park Tennis Centre", place_id: farrer.id, scope: "this_lesson" }
    ask = lambda do |verb, path, **more|
      public_send(verb, "/api/v1/coach/lessons/#{lesson.id}#{path}", params: { **place, **more }, headers: auth(:daniel), as: :json)
      response.parsed_body
    end
    with_places do
      with_trips do |trips|
        trips.default = FURTHER
        said = ask.(:post, "/place_charge")
        assert_matches_example "coach_place_charge_choice.json", said
        assert_equal "This place has a S$30 distance charge. When you save, the lesson link shows the new price.", said["line"]
        [ "false", nil, 0, "no" ].each do |wrong|
          assert_equal "charge_distance", ask.(:patch, "", charge_distance: wrong).dig("error", "code")
          assert_response :unprocessable_entity
        end
        assert_equal "place_charge_changed", ask.(:patch, "", charge_distance: false, shown: { place_charge: "older" }).dig("error", "code")
        assert_response :conflict
        assert_nil lesson.place_id
        ask.(:patch, "", charge_distance: false, shown: { place_charge: said["seen"] })
        assert_response :ok
        assert_equal [ farrer.id, 0 ], [ lesson.place_id, lesson.surcharge_cents ]
      end
    end
  end

  test "hicoach.app and the app say it to each of them, and the coach's lesson shows the new charge" do
    make
    paid_early
    give_card(lisa)
    daniel_moves(FURTHER)
    [ lisa, sarah ].each { _1.update!(password: "correct-horse") }
    path = "/l/#{@made.display_code}"
    { lisa: [ "S$110", 11_000 ], sarah_koh: [ "S$80", nil ] }.each do |who, (money, cents)|
      get "/api/v1/student/lesson_links/#{@made.display_code}", headers: auth(who)
      app = response.parsed_body
      assert_equal money, app["rows"].find { _1["label"] == "Price" }["value"]
      assert_equal cents, app.dig("accept", "shown_cents") if cents
    end
    get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel)
    assert_includes response.body, "S$30 · 10 km or more from where your trips start"

    { lisa: "S$110", sarah_koh: "S$80" }.each do |who, money|
      reset!
      post "/auth/password", params: { email: users(who).email, password: "correct-horse", return_to: path }
      get path
      assert_select "dd", text: money
      assert_select "input[name=shown_cents][value='11000']", who == :lisa ? 1 : 0
    end
  end

  test "declining on a page from before the money was taken declines nothing: the page says what becomes of it, and one more press declines" do
    make for_sarah: true
    pick NEAR
    sarah.update!(password: "correct-horse")
    post "/auth/password", params: { email: sarah.email, password: "correct-horse" }
    decline = "/l/#{link.display_code}/decline"
    get decline
    assert_select ".web-lines p", /Nothing is charged/
    old = css_select("input[name=shown]").sole["value"]
    paid_early

    post decline, params: { shown: old }
    assert_redirected_to decline
    assert_equal "waiting_for_student", lesson.status
    follow_redirect!
    assert_select ".web-error", "What happens to the money for this lesson has changed, so it isn't declined yet. Check it and press again."
    assert_select ".web-lines p", /The S\$80 already taken from the card comes back as 1 h of credit\./

    post decline, params: { shown: css_select("input[name=shown]").sole["value"] }
    assert_equal "cancelled", lesson.status
  end
end
