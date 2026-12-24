require "test_helper"

# "Book now", "Pay S$80 now" and "Approve with your bank" on hicoach.app hold and take what the page said, or nothing
# (spec, "Charging and credits", 13). Each page sends its amount back (shown_cents).
# Sat 12 Dec 2026, 8:45 am: Lisa Moh, who pays for Chloe's lessons, reads a page and the amount changes before she presses.
class WebAmountShownTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  SUNDAY = "2026-12-13T09:00:00+08:00".freeze
  CHANGED = "The amount to pay changed. Check the new amount and try again.".freeze
  PRICE_CHANGED = "The price changed. Check the new price and try again.".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    @sport = CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PAGE }
  end

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def dearer = @sport.update!(hourly_rate_cents: 9000)
  def asked = Lesson.where(payer: lisa, status: "waiting_for_coach", created_via: "student_booking")

  # What the page's script puts in the form: the money line's words and its amount.
  def money(params)
    get "#{PAGE}/money", params: params
    css_select("[data-book-money-line]").sole.then { [ _1.text, _1["data-shown-cents"] ] }
  end

  def owe(at, cents = 8000)
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("#{at} 10:00"), ends_at: t("#{at} 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: cents, reason: "issuer_declined")
  end

  # The amount the page's Pay now, or its card form's button, sends back.
  def pay_now
    get "/account/card"
    [ css_select("form[action='/account/card/pay'] button").sole.text, css_select("form[action='/account/card/pay'] input[name=shown_cents]").sole["value"] ]
  end

  def card_button = css_select("#card-start").sole["data-shown-cents"]

  test "the coach's rate goes up after the page was read: Book now holds nothing, and the page has the new price and what was typed" do
    give_card(lisa)
    with_payments do |fake|
      get PAGE
      assert_equal [ "" ], css_select("[data-book-form] input[type=hidden][name=shown_cents]").map { _1["value"].to_s }, "nothing is picked yet"
      assert_nil money({}).last.presence
      line, shown = money(times: [ SUNDAY ])
      assert_match(/\ADaniel has to accept first\. S\$80 is held on your card/, line)
      assert_equal "8000", shown
      dearer

      post "#{PAGE}/book", params: { times: [ SUNDAY ], length: "60", note: "Backhand, please.", learner_id: learners(:chloe).id, shown_cents: shown }
      assert_redirected_to %r{#{PAGE}\?length=60\z}
      assert_empty asked
      assert_empty fake.held
      follow_redirect!
      assert_select ".web-error", PRICE_CHANGED
      assert_select "input[name='times[]'][checked]", 1
      assert_select "textarea[name=note]", "Backhand, please."
      assert_select "input[name=learner_id][value='#{learners(:chloe).id}'][checked]"

      line, shown = money(times: [ SUNDAY ], length: "60")
      assert_match(/\ADaniel has to accept first\. S\$90 is held on your card/, line)
      post "#{PAGE}/book", params: { times: [ SUNDAY ], length: "60", shown_cents: shown }
      assert_equal [ 9000 ], asked.sole.card_payments.map(&:amount_cents)
    end
  end

  test "a custom time and a weekly lesson are held to the same: the page comes back with the time still picked" do
    give_card(lisa)
    with_payments do
      custom = { day: "2026-12-14", starts: "14:00", minutes: "75" }
      _, shown = money(custom)
      weekly, each = money(times: [ SUNDAY ], repeat: "1")
      assert_match(/\AS\$80 a lesson\./, weekly)
      assert_equal %w[10000 8000], [ shown, each ]
      dearer

      post "#{PAGE}/book", params: { **custom, shown_cents: shown }
      follow_redirect!
      assert_select ".web-error", PRICE_CHANGED
      assert_select ".web-book-picked li", /Mon 14 Dec, 2:00 to 3:15 pm/
      post "#{PAGE}/book", params: { times: [ SUNDAY ], repeat: "1", shown_cents: each }
      follow_redirect!
      assert_select ".web-error", PRICE_CHANGED
      assert_select "input[name=repeat][checked]"
      assert_empty asked
      assert_empty RecurringSeries.where(payer: lisa, status: "waiting_for_coach")
    end
  end

  test "the card step sends the amount it says, not the one the booking page had" do
    with_payments do
      _, shown = money(times: [ SUNDAY ])
      dearer
      post "#{PAGE}/book", params: { times: [ SUNDAY ], shown_cents: shown }
      assert_select ".web-book-money", /\ADaniel has to accept first\. S\$90 is held on your card/
      assert_equal [ "9000" ], css_select("#card-ask input[name=shown_cents]").map { _1["value"] }
    end
  end

  test "another lesson comes to be owed after the page was read: Pay S$80 now takes nothing, and the page has the new amount" do
    give_card(lisa)
    owe("2026-12-10")
    with_payments do |fake|
      assert_equal [ "Pay S$80 now", "8000" ], shown = pay_now
      owe("2026-12-11")

      post "/account/card/pay", params: { return_to: PAGE, shown_cents: shown.last }
      assert_redirected_to "/account/card?return_to=#{CGI.escape(PAGE)}"
      follow_redirect!
      assert_select ".web-error", CHANGED
      assert_empty fake.captured
      assert_equal 2, UnpaidCharge.owing.where(payer: lisa).count

      assert_equal [ "Pay S$160 now", "16000" ], shown = pay_now
      post "/account/card/pay", params: { shown_cents: shown.last }
      assert_equal [ 8000, 8000 ], fake.captured.map(&:last)
      # Pressed again on the page as it was: nothing is owed, so nothing is refused or taken.
      post "/account/card/pay", params: { shown_cents: shown.last }
      follow_redirect!
      assert_select ".web-error:not([hidden])", 0
      assert_equal 2, fake.captured.size
    end
  end

  test "a new card pays only what the page said: else it is saved and nothing is taken, also when nothing was owed" do
    with_payments do |fake|
      [ [ "0", nil ], [ "8000", owe("2026-12-10") ] ].each_with_index do |(shown, _), i|
        UnpaidCharge.where(payer: lisa).update_all(paid_at: Time.current) if i.zero?
        get "/account/card"
        assert_equal shown, card_button
        post "/account/card/setup", params: { shown_cents: shown }, as: :json
        intent = response.parsed_body.fetch("intent_id")
        fake.complete_setup(intent)
        late = owe("2026-12-0#{8 + i}")

        post "/account/card", params: { intent_id: intent, shown_cents: shown }, as: :json
        assert_equal [ "Visa ending 4242", "/account/card" ], response.parsed_body.values_at("card", "next")
        get "/account/card"
        assert_select ".web-error", CHANGED
        assert_empty fake.captured
        assert_nil late.reload.paid_at
        late.destroy!
        UnpaidCharge.where(payer: lisa).update_all(paid_at: nil)
      end
    end
  end

  test "Approve with your bank starts no payment for another amount: the page opens again with the new one and why" do
    give_card(lisa)
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    path = "/account/pay/#{lesson.id}"
    with_payments do
      get path
      shown = css_select("#pay-start").sole["data-shown-cents"]
      assert_equal "8000", shown
      # Daniel moves it to a place with a distance charge.
      lesson.update!(surcharge_cents: 1000)

      post "#{path}/setup", params: { shown_cents: shown }, as: :json
      assert_response :unprocessable_entity
      assert_equal({ "error" => CHANGED, "reload" => true }, response.parsed_body)
      assert_empty lesson.card_payments
      get path
      assert_select ".web-error", text: CHANGED
      assert_select ".web-box-lead", /S\$90 is held/
      post "#{path}/setup", params: { shown_cents: css_select("#pay-start").sole["data-shown-cents"] }, as: :json
      assert_response :ok
      assert_equal 9000, lesson.card_payments.sole.amount_cents
    end
  end

  test "a page from before the amount was sent back works as it did" do
    give_card(lisa)
    owe("2026-12-10")
    with_payments do |fake|
      post "/account/card/pay"
      assert_equal [ 8000 ], fake.captured.map(&:last)
      post "#{PAGE}/book", params: { times: [ SUNDAY ] }
      assert_equal 8000, asked.sole.rate_cents
    end
  end
end
