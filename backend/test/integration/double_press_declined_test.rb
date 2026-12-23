require "test_helper"
require "support/at_once"

# The same request sent twice at the same moment, each on its own database connection as for real, while the bank is
# asked about the first one's card: the second waits for that answer and says it, on the booking page, on a skipped
# week's page and in the app. Tue 5 Jan 2027, 9:00 am.
class DoublePressDeclinedTest < ActionDispatch::IntegrationTest
  include AtOnce

  NOT_HELD = "Your card was declined or couldn't be checked, so nothing is booked. Check your card, then try again.".freeze
  SENT = "Mia has your request. You'll be told when Mia answers.".freeze

  setup do
    @ann.update!(password: "correct-horse", whatsapp_number: "+6591239998")
    @customer = @ann.airwallex_customer_id
  end

  # A browser tab signed in as Ann.
  def tab
    open_session.tap { _1.post "/auth/password", params: { email: @ann.email, password: "correct-horse", return_to: "/home" } }
  end

  # Presses in one tab, and again in another while the bank is asked about the first. The times the bank was asked.
  def press_twice(first, second)
    asked, go = Queue.new, gate
    ask = @bank.method(:confirm_hold)
    @bank.define_singleton_method(:confirm_hold) do |*args, **more|
      asked << true
      go.pop
      ask.call(*args, **more)
    end
    one = on_its_own_connection(&first)
    assert asked.pop(timeout: 15), "the bank was never asked"
    two = on_its_own_connection(&second)
    wait_until("the second waits, or is done") { waiting_for_a_coach == 1 || !two.alive? }
    assert two.alive?, "the second answered before the bank did"
    go.close
    assert [ one, two ].all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ :done, :done ], [ one.value, two.value ]
    ActiveRecord::Base.connection.clear_query_cache
    assert_equal 0, asked.size, "the bank was asked again"
    assert_equal 0, advisory_locks, "a lock was left behind"
  end

  def book_in(session) = -> { session.post "/mia-seah/book", params: { times: [ "2027-01-07T10:00:00+08:00" ], shown_cents: 8000 } }
  def error_in(session) = session.request.flash[:book_error] || session.request.flash[:error]

  def skipped_week
    weekly_asked(@ann, "2027-01-08 10:00")
    CardHoldsJob.perform_now
    series = RecurringSeries.find_by!(payer: @ann)
    Coach::SeriesWeekSkip.new(mia, series, date: "2027-01-22", now: now).call
    SkippedWeeks.for_user(ann, now: now).sole.id
  end

  test "Book now pressed twice with a card that is declined: both say nothing is booked, and the bank is asked once" do
    @bank.declines << @customer
    one, two = tab, tab
    press_twice(book_in(one), book_in(two))
    assert_equal [ Copy.refusal("book_card_declined"), NOT_HELD ], [ error_in(one), error_in(two) ]
    two.follow_redirect!
    assert_includes two.response.body, "Change your card"
    assert_equal [ 0, 0 ], [ Lesson.count, CardPayment.count ]
    assert_equal 0, Notification.where(kind: "booking_requested").count
  end

  test "Book now pressed twice with a good card: both open the one lesson, held once" do
    one, two = tab, tab
    press_twice(book_in(one), book_in(two))
    path = "http://www.example.com/home/lessons/#{Lesson.sole.id}"
    assert_equal [ path, path ], [ one.response.location, two.response.location ]
    assert_equal [ 1, 1 ], [ @bank.held.size, Notification.where(kind: "booking_requested").count ]
  end

  test "Book now pressed twice and the bank wants to approve the payment: both go to approving it" do
    @bank.asks_first << @customer
    one, two = tab, tab
    press_twice(book_in(one), book_in(two))
    assert_match %r{/account/pay/#{Lesson.sole.id}}, one.response.location
    assert_equal one.response.location, two.response.location
  end

  test "Ask Mia pressed twice with a card that is declined: the second is back on the week with why, and what was picked" do
    page = "/home/weeks/#{skipped_week}"
    before = Lesson.count
    @bank.declines << @customer
    one, two = tab, tab
    ask = ->(session) { -> { session.post page, params: { times: [ "2027-01-07T15:00:00+08:00" ], note: "Any court" } } }
    press_twice(ask.(one), ask.(two))
    assert_equal [ Copy.refusal("book_card_declined"), NOT_HELD ], [ error_in(one), error_in(two) ]
    assert_equal "http://www.example.com#{page}", two.response.location
    two.follow_redirect!
    assert_select Nokogiri::HTML5(two.response.body), "textarea[name=note]", "Any court"
    assert_equal before, Lesson.count
  end

  test "the app sends Ask Mia again while the bank is asked: the same request when it is held, and why when it is declined" do
    path = "/api/v1/student/skipped_weeks/#{skipped_week}"
    one, two = open_session, open_session
    post "/api/v1/sessions", params: { email: @ann.email, password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))
    ask = ->(session) { -> { session.post path, params: { times: [ "2027-01-07T15:00:00+08:00" ] }, headers: headers, as: :json } }
    @bank.declines << @customer
    press_twice(ask.(one), ask.(two))
    assert_equal [ [ 409, "card_declined", Copy.refusal("book_card_declined") ], [ 409, "card_declined", NOT_HELD ] ],
                 [ one, two ].map { [ _1.response.status, *_1.response.parsed_body["error"].values_at("code", "message") ] }

    @bank.declines.clear
    held = @bank.held.size
    press_twice(ask.(one), ask.(two))
    answers = [ one, two ].map { [ _1.response.status, _1.response.parsed_body["notice"], _1.response.parsed_body.dig("lesson", "id") ] }
    assert_equal [ [ 200, SENT, Lesson.find_by!(created_via: "skipped_week").id ] ] * 2, answers
    assert_equal held + 1, @bank.held.size
  end
end
