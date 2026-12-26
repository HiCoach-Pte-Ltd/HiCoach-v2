require "test_helper"

# Airwallex took the money for a lesson link where it was only to hold it (spec, "Money taken early", Joshua, 23 Dec 2026).
# What the one who paid reads, on hicoach.app's link page and the app's screen of it, and the one notice they get when the
# link closes and the money becomes credit. Sat 12 Dec 2026, 8:45 am; Daniel's lesson is Thu 17 Dec at 10:00 am, S$80.
class LinkMoneyTakenEarlyTest < ActionDispatch::IntegrationTest
  CAME_BACK = "The S$80 already taken from your card came back as 1 h of credit for booked or new lessons with Daniel.".freeze
  NOT_BOOKED = "Your lesson with Daniel on Thu 17 Dec, 10:00 am isn't booked. #{CAME_BACK}".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    [ sarah, marcus ].each { give_card(_1) }
    CoachStudent.find_or_create_by!(coach_profile: daniel, payer: sarah, learner: learners(:sarah_koh)) { _1.joined_on = Date.new(2026, 9, 1) }
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def marcus = users(:marcus)
  def now = Time.current

  # A link anyone can open, or one for Sarah.
  def link(for_sarah: false, **overrides)
    student = for_sarah ? { learner_id: learners(:sarah_koh).id, payer_id: sarah.id } : { new: true }
    params = { student: student, starts_at: t("2026-12-17 10:00").iso8601, duration_minutes: 60, repeats: false, place_chosen_by: "coach",
               location_name: "Condo court, East Coast", court_booker: "student", title: "First lesson" }.merge(overrides)
    LessonLinks::Create.new(daniel, ActionController::Parameters.new(params), now: now).call
  end

  # Sarah approves the payment with her bank, and Airwallex takes the money.
  def paid_early(made)
    intent = Payments::Approval.new(made.first_lesson, sarah, now: now).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    made
  end

  def page(made, user = sarah) = LessonLinks::Page.new(LessonLink.find(made.id), user, now: now)
  def confirm(made, user, name) = LessonLinks::Confirm.new(LessonLink.find(made.id), user, now: now, learner_name: name).call
  # Every notice Sarah has had about the lesson since the link was sent to her, as her phone and her list say it.
  def told(user = sarah)
    Notification.where(user: user).where.not(kind: "lesson_link_sent").order(:id).filter_map { Push::Words.for(_1) }.map { [ _1.title, _1.body, _1.address ] }
  end
  # For a second link in one test: the credit from the first would pay for it.
  def start_again = [ Notification, CreditUse, CreditBatch ].each(&:delete_all)
  def credit = CreditBatch.where(payer: sarah, source: "taken_early").sum(:minutes)
  def assert_told_once = assert_equal([ [ "Lesson on Thu 17 Dec not booked", NOT_BOOKED, "/my/packages" ] ], told)

  test "while the link is open the page says the money is taken already and pays for the lesson, and accepting does that" do
    made = paid_early(link)
    assert_equal "S$80 was already taken from your card. It pays for this lesson once you accept. Free to cancel until 24 hours before.",
                 page(made).payment_line.sub(/Free to cancel until .+\./, "Free to cancel until 24 hours before.")
    assert_nil page(made).paying_card
    # After her bank's screen, which brings her back to the link.
    assert_equal "Payment for Thu 17 Dec, 10:00 am approved. S$80 was already taken from your card. It pays for this lesson once you accept.",
                 Payments::Approval.new(made.first_lesson.reload, sarah, now: now).approved_line(made.first_lesson.card_payments.sole)
    # Nobody else reads of it.
    [ nil, marcus ].each { |user| assert_no_match(/already taken/, [ page(made, user).payment_line, page(made, user).decline_line ].join) }
    assert_match(/\AS\$80 is held on your card when you accept\./, page(made, marcus).payment_line)
    assert page(made, marcus).paying_card

    confirm(made, sarah, "Sarah Koh")
    assert_equal [ "confirmed", [ [ "held", 8000 ] ], 0 ],
                 [ made.first_lesson.reload.status, made.first_lesson.card_payments.pluck(:status, :charged_cents), credit ]
    assert_no_match(/already taken|came back/, page(made).intro.to_s)
    assert_empty told
  end

  test "a weekly lesson: the money pays for the first lesson, and the later ones are held as ever" do
    made = paid_early(link(for_sarah: true, repeats: true))
    assert_match(/S\$80 was already taken from your card\. It pays for the first lesson once you accept\. Each later lesson's price is held on your card 6 days before it\./,
                 page(made).payment_line)
    assert page(made).paying_card

    travel_to t("2026-12-17 11:00")
    LessonLinks::Expire.new(now: now).call
    assert_equal [ [ "Weekly lesson not booked", "Your weekly lesson with Daniel, Thursdays at 10:00 am, isn't booked. #{CAME_BACK}", "/my/packages" ] ], told
    assert_includes page(made).intro, CAME_BACK
  end

  test "the coach takes back a weekly lesson link, with what the screen said sent back: her notice says what became of the money" do
    made = paid_early(link(for_sarah: true, repeats: true))
    first = -> { Lesson.find(made.first_lesson.id) }
    back = { scope: "this_lesson", reason: nil, now: now }
    Lessons::CancelByCoach.new(daniel, first.call, **back, shown: Coach::CancellationPreview.new(daniel, first.call, **back).call[:shown]).call
    assert_equal 60, credit
    body = Notification.find_by!(user: sarah, kind: "lesson_cancelled_by_coach").body
    assert_includes body, CAME_BACK
    assert_no_match(/Nothing is charged/, body)
  end

  test "credit Sarah gets after the money was taken stays hers: the page says the money pays, and it does" do
    made = paid_early(link)
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: now, expires_on: "2027-06-30")
    assert_match(/\AS\$80 was already taken from your card\. It pays for this lesson once you accept\. Free/, page(made).payment_line)
    LessonLinks::Confirm.new(made, sarah, now: now, learner_name: "Sarah Koh", shown_cents: page(made).shown_cents).call
    assert_equal [ "confirmed", 0, [ [ "held", 8000 ] ] ],
                 [ *made.first_lesson.reload.values_at(:status, :reserved_credit_minutes), made.first_lesson.card_payments.pluck(:status, :charged_cents) ]
    assert_equal 60, Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: now).minutes
    assert_empty told
  end

  # Accept failed with an error the first time, and worked the second.
  test "credit for part of the lesson came after the money was taken: Sarah presses Accept once, and the money pays" do
    [ true, false ].each_with_index do |new_app, i|
      start_again
      made = paid_early(link(starts_at: t("2026-12-17 #{10 + (2 * i)}:00").iso8601))
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: now, expires_on: "2027-06-30")
      LessonLinks::Confirm.new(made, sarah, now: now, learner_name: "Sarah Koh", shown_cents: (page(made).shown_cents if new_app)).call
      booked = made.first_lesson.reload
      assert_equal [ "confirmed", 0, [ [ "held", 8000 ] ] ], [ booked.status, booked.reserved_credit_minutes, booked.card_payments.pluck(:status, :charged_cents) ]
      assert_equal [ [ "waiver", 30, 0 ] ], CreditBatch.where(payer: sarah).map { [ _1.source, _1.minutes, _1.taken_minutes ] }
    end
  end

  test "the money paid beside credit, and more credit came since: together they pay for all of it, and the card is asked for nothing" do
    give = ->(minutes) { CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: minutes, added_at: now, expires_on: "2027-06-30") }
    give.(30)
    made = paid_early(link)
    give.(15)
    LessonLinks::Confirm.new(made, sarah, now: now, learner_name: "Sarah Koh").call
    booked = made.first_lesson.reload
    # The 30 min she had then and the S$40 pay for the lesson; the 15 min she got since stays hers.
    assert_equal [ "confirmed", 30, [ [ "held", 4000 ] ] ], [ booked.status, booked.reserved_credit_minutes, booked.card_payments.pluck(:status, :charged_cents) ]
    travel_to booked.ends_at + 5.minutes
    [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
    assert_equal [ [ "charged", 4000 ] ], booked.card_payments.reload.pluck(:status, :charged_cents)
    assert_equal booked.fee.coach_receives_cents(4000), daniel.coach_earnings.where(lesson: booked).sum(:amount_cents)
    assert_equal 0, LeftOverPayment.count
    assert_equal 15, Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: now).minutes
  end

  test "money that paid for the part beside Sarah's credit: the page names both" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: now, expires_on: "2027-06-30")
    made = paid_early(link)
    assert_match(/\AThis lesson uses 30 min of your credit with Daniel\. S\$40 was already taken from your card\. It pays for the rest once you accept\. Free/, page(made).payment_line)
    confirm(made, sarah, "Sarah Koh")
    assert_equal [ 30, [ [ "held", 4000 ] ] ], [ made.first_lesson.reload.reserved_credit_minutes, made.first_lesson.card_payments.pluck(:status, :charged_cents) ]
  end

  test "the lesson costs more than was taken: the page says the money pays its part and what the card still pays, and one press does it" do
    made = paid_early(link)
    made.first_lesson.update!(surcharge_cents: 1000, surcharge_km: 5)
    assert_match(/\AS\$80 was already taken from your card\. It pays for part of this lesson once you accept\. S\$10 is held on your card/, page(made).payment_line)
    LessonLinks::Confirm.new(made, sarah, now: now, learner_name: "Sarah Koh", shown_cents: page(made).shown_cents).call
    assert_equal [ "confirmed", 60 ], made.first_lesson.reload.values_at(:status, :reserved_credit_minutes)
    assert_empty told
  end

  test "Sarah declines: asked first and told after what becomes of the money, on the web and in the app, with no notice" do
    made = paid_early(link)
    before = "You can't undo this, and Daniel is told. The S$80 already taken from the card comes back as 1 h of credit."
    path = "/l/#{made.display_code}"
    sarah.update!(password: "correct-horse")
    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: path }
    get path
    assert_select ".web-ask .web-money", /\AS\$80 was already taken from your card\. It pays for this lesson once you accept\./
    assert_select ".web-pay-card", count: 0
    get "#{path}/decline"
    assert_select ".web-lines p", before

    api = "/api/v1/student/lesson_links/#{made.display_code}"
    get api, headers: auth(:sarah_koh)
    assert_equal before, response.parsed_body.dig("decline", "line")
    assert_match(/\AS\$80 was already taken/, response.parsed_body["payment_line"])
    post "#{api}/decline", headers: auth(:sarah_koh)
    assert_equal "You declined this lesson. #{CAME_BACK}", response.parsed_body["notice"]
    after = "#{CAME_BACK} If another time suits you better, message Daniel."
    assert_equal [ after ], response.parsed_body.dig("lesson_link", "lines")
    get path
    assert_includes css_select("main").text.squish, after
    assert_no_match(/Nothing is charged/, response.body)
    assert_equal 60, credit
    assert_empty told
  end

  test "the link runs out: one notice, however often the timer runs, and the page says the same" do
    [ false, true ].each do |for_sarah|
      start_again
      made = paid_early(link(for_sarah: for_sarah, starts_at: t("2026-12-17 #{for_sarah ? 12 : 10}:00").iso8601))
      travel_to made.first_lesson.ends_at + 1.minute
      # The timer hasn't come yet.
      assert_equal "It wasn't accepted before the lesson's end. Ask Daniel for a new link. The S$80 already taken from the card comes back as 1 h of credit.",
                   page(made).intro
      3.times { LessonLinks::Expire.new(now: now).call }
      # That the link was sent is told once, as it was made: nothing about accepting it comes now, nor could its push still go.
      sent = Notification.where(user: sarah, kind: "lesson_link_sent")
      assert_equal (for_sarah ? [ [ t("2026-12-12 08:45"), true ] ] : []), sent.map { [ _1.created_at, Push::Words.for(_1).expires_at < now ] }
      assert_equal [ NOT_BOOKED.sub("10:00 am", for_sarah ? "12:00 pm" : "10:00 am") ], told.map(&:second)
      assert_equal "It wasn't accepted before the lesson's end. Ask Daniel for a new link. #{CAME_BACK}", page(made).intro
      assert_equal 60, credit
      travel_to t("2026-12-12 08:45")
    end
  end

  test "Daniel takes the link back, or sets a holiday over it: one notice" do
    [ ->(made) { Lessons::CancelByCoach.new(daniel, made.first_lesson, reason: nil, scope: "this_lesson", now: now).call },
      ->(_) { Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17), now: now).call } ].each do |close|
      start_again
      made = paid_early(link)
      close.(made)
      assert_told_once
      assert_equal "Ask Daniel for a new link if you'd like another lesson. #{CAME_BACK}", page(made).intro
      # Someone else with the link's address reads nothing of Sarah's money.
      assert_equal "Ask Daniel for a new link if you'd like another lesson.", page(made, marcus).intro
    end
  end

  test "another booking takes the time: one notice, and the page says both" do
    made = paid_early(link)
    Requests::AcceptBooking.new(daniel, create_request(learner: :marcus, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00")), now: now).call
    assert_told_once
    assert_equal "This time was taken before it was accepted. Pick a new time on Daniel's booking page. #{CAME_BACK}", page(made).intro
  end

  test "a link sent to Sarah: the notice that Daniel took it back, or that the time is taken, says it, so there is no second one" do
    made = paid_early(link(for_sarah: true))
    Lessons::CancelByCoach.new(daniel, made.first_lesson, reason: nil, scope: "this_lesson", now: now).call
    assert_equal [ 1, true ], [ told.size, told.sole.second.include?(CAME_BACK) ]

    start_again
    paid_early(link(for_sarah: true))
    Requests::AcceptBooking.new(daniel, create_request(learner: :marcus, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00")), now: now).call
    assert_equal [ 1, true ], [ told.size, told.sole.second.include?(CAME_BACK) ]
  end

  test "Sarah presses Accept once the time has gone: the page says it, with no notice; when Marcus presses it, Sarah gets one" do
    made = paid_early(link)
    create_confirmed(learner: :marcus, starts_at: t("2026-12-17 10:30"), ends_at: t("2026-12-17 11:30"))
    assert_equal :taken, confirm(made, sarah, "Sarah Koh").status
    assert_includes page(made).intro, CAME_BACK
    assert_empty told

    start_again
    other = paid_early(link(starts_at: t("2026-12-17 14:00").iso8601))
    create_confirmed(learner: :marcus, starts_at: t("2026-12-17 14:30"), ends_at: t("2026-12-17 15:30"))
    assert_equal :taken, confirm(other, marcus, "Marcus Tan").status
    assert_equal [ NOT_BOOKED.sub("10:00 am", "2:00 pm") ], told.map(&:second)
  end

  test "Marcus accepts or declines the link Sarah paid for: Sarah is told once and Marcus reads nothing of it" do
    made = paid_early(link)
    confirm(made, marcus, "Marcus Tan")
    assert_told_once
    assert_equal "Sign in with the account that booked it to see the details. #{CAME_BACK}", page(made).intro
    assert_no_match(/S\$80 already|came back/, [ page(made, marcus).confirmed_line, *told(marcus).flatten ].join)

    start_again
    other = paid_early(link(starts_at: t("2026-12-17 14:00").iso8601))
    LessonLinks::Decline.new(other, marcus, now: now).call
    assert_equal [ NOT_BOOKED.sub("10:00 am", "2:00 pm") ], told.map(&:second)
    assert_equal "You declined this lesson. Nothing is charged.", page(other, marcus).declined_notice
  end

  test "a link nobody's card was charged for says and tells what it always did" do
    made = link(for_sarah: true)
    assert_equal "You can't undo this. Nothing is charged, and Daniel is told.", page(made).decline_line
    LessonLinks::Decline.new(made, sarah, now: now).call
    assert_equal [ "You declined this lesson. Nothing is charged.", "Nothing is charged. If another time suits you better, message Daniel." ],
                 [ page(made).declined_notice, page(made).intro ]
    assert_empty told
  end
end
