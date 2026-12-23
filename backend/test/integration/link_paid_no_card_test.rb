require "test_helper"

# Sarah's card was charged early for a lesson link, and she has no card any more when she accepts it (spec, "Money taken
# early"). When the money pays for all of it, no card is asked for; while something is still to be paid, it is.
# Sat 12 Dec 2026, 8:45 am; Daniel's lesson is Thu 17 Dec at 10:00 am, S$80.
class LinkPaidNoCardTest < ActionDispatch::IntegrationTest
  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.find_or_create_by!(coach_profile: daniel, payer: sarah, learner: learners(:sarah_koh)) { _1.joined_on = Date.new(2026, 9, 1) }
    @card = give_card(sarah)
    sarah.update!(password: "correct-horse")
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def now = Time.current
  def lesson = Lesson.find(@made.first_lesson.id)
  def page = LessonLinks::Page.new(LessonLink.find(@made.id), sarah, now: now)
  def path = "/l/#{@made.display_code}"
  def accept = LessonLinks::Confirm.new(LessonLink.find(@made.id), sarah, now: now, learner_name: "Sarah Koh", shown_cents: page.shown_cents).call.status

  def link(repeats: false)
    student = repeats ? { learner_id: learners(:sarah_koh).id, payer_id: sarah.id } : { new: true }
    params = { student: student, starts_at: t("2026-12-17 10:00").iso8601, duration_minutes: 60, repeats: repeats, place_chosen_by: "coach",
               location_name: "Condo court, East Coast", court_booker: "student", title: "First lesson" }
    @made = LessonLinks::Create.new(daniel, ActionController::Parameters.new(params), now: now).call
  end

  def paid_early
    intent = Payments::Approval.new(lesson, sarah, now: now).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
  end

  def no_card_any_more = @card.update!(status: "disabled", replaced_at: now)

  # What the app asks for before Accept.
  def app_accept
    get "/api/v1/student/lesson_links/#{@made.display_code}", headers: auth(:sarah_koh)
    response.parsed_body.fetch("accept")
  end

  # Neither the pages nor Accept go on without a card, and the money stays where it was.
  def assert_card_asked
    assert page.card_missing?
    assert_equal "Add a card to accept", app_accept.fetch("blocked")&.fetch("button")
    before = CardPayment.where(lesson: lesson).pluck(:status, :charged_cents)
    assert_equal "card_needed", assert_raises(Requests::Refused) { accept }.code
    assert_equal [ "waiting_for_student", before ], [ lesson.status, CardPayment.where(lesson: lesson).pluck(:status, :charged_cents) ]
  end

  def finish
    travel_to lesson.ends_at + 5.minutes
    [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
  end

  test "the money pays for all of it: the page and the app offer Accept, it books, and the coach is paid at the end" do
    link
    paid_early
    no_card_any_more
    assert_nil app_accept.fetch("blocked")
    post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: path }
    get path
    assert_select "#link-confirm button", "Accept"
    assert_no_match(/Add a card/, css_select("main").text)
    assert_match(/\AS\$80 was already taken from your card\. It pays for this lesson once you accept\./, css_select(".web-money").text.squish)

    post "#{path}/confirm", params: { learner_name: "Sarah Koh", shown_cents: "8000" }
    assert_equal "confirmed", lesson.status
    finish
    assert_equal [ "completed", [ [ "charged", 8000 ] ] ], [ lesson.status, lesson.card_payments.pluck(:status, :charged_cents) ]
    assert_equal lesson.fee.coach_receives_cents(8000), daniel.coach_earnings.where(lesson: lesson).sum(:amount_cents)
    assert_nil lesson.unpaid_charge
  end

  test "a card that has run out is the same as none, and a late cancellation is paid from the money" do
    link
    paid_early
    @card.update!(expiry_month: 11, expiry_year: 2026)
    assert_not page.card_missing?
    assert_equal :confirmed, accept
    travel_to t("2026-12-17 08:00")
    Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: now).call
    CardChargesJob.perform_now
    assert_equal [ [ "charged", 8000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
    assert_nil lesson.unpaid_charge
  end

  test "one week of a weekly lesson sent as a link: its own money pays for it, so no card is asked for" do
    link
    paid_early
    no_card_any_more
    lesson.update_columns(recurring_series_id: recurring_series(:chloe_saturdays).id)
    assert_not page.card_missing?
  end

  test "a distance charge still to be paid: a card is asked for" do
    link
    paid_early
    no_card_any_more
    lesson.update!(surcharge_cents: 1000, surcharge_km: 5)
    assert_card_asked
  end

  # Beside the 30 min she got since, the lesson costs her card S$80: by chance what was taken, but S$40 of it is distance.
  test "a distance charge still to be paid while the card's part is by chance what was taken: a card is asked for" do
    link
    paid_early
    no_card_any_more
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: now, expires_on: "2027-06-30")
    lesson.update!(surcharge_cents: 4000, surcharge_km: 5)
    assert_card_asked
  end

  test "beside her own credit the money pays for the rest: no card is asked for" do
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 30, added_at: now, expires_on: "2027-06-30")
    link
    paid_early
    no_card_any_more
    assert_nil app_accept.fetch("blocked")
    assert_equal :confirmed, accept
    finish
    assert_equal [ [ "charged", 4000 ] ], lesson.card_payments.pluck(:status, :charged_cents)
    assert_nil lesson.unpaid_charge
  end

  test "a longer lesson, so more to pay: a card is asked for" do
    link
    paid_early
    no_card_any_more
    lesson.update!(ends_at: t("2026-12-17 11:30"))
    assert_card_asked
  end

  test "a weekly lesson: the later weeks are paid by card, so one is asked for" do
    link(repeats: true)
    paid_early
    no_card_any_more
    assert_card_asked
  end

  test "nothing was taken, or it was from someone else's card: a card is asked for" do
    link
    no_card_any_more
    assert_card_asked

    give_card(users(:marcus))
    intent = Payments::Approval.new(lesson, users(:marcus), now: now).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    assert_card_asked
  end
end
