require "test_helper"
require "support/at_once"

# Ann presses Pay for Mia's 10 hours of tennis twice, and the bank takes longer to answer the first than the live web
# server's database lets the second wait (30 seconds, config/database.yml; 1 second here). Nobody knows yet whether the
# package is bought, and that is what the second is told, not an error page (Packages::Buy#locked). Tue 5 Jan 2027.
class PackageStillCheckedTest < ActionDispatch::IntegrationTest
  include AtOnce

  STILL = "A payment for this package is still being checked, so it may or may not go through. Look here again in a minute before you pay.".freeze

  setup do
    @ann.update!(password: "correct-horse", whatsapp_number: "+6591239998")
    package = Package.create!(coach_profile: @mia, sport: @tennis, hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: @mia, package: package, payer: @ann)
  end

  def browser
    open_session.tap { _1.post "/auth/password", params: { email: @ann.email, password: "correct-horse", return_to: "/" } }
  end

  # The first press is at the bank until the database has stopped the second one's wait.
  def pressed_twice(first, second)
    asked, go = Queue.new, gate
    ask = @bank.method(:confirm_hold)
    @bank.define_singleton_method(:confirm_hold) do |*args, **more|
      asked << true
      go.pop
      ask.call(*args, **more)
    end
    one = on_its_own_connection(&first)
    assert asked.pop(timeout: 15), "the bank was never asked"
    two = on_its_own_connection do
      connection = ActiveRecord::Base.connection
      connection.execute("SET statement_timeout = '1s'")
      second.call
    ensure
      connection.execute("RESET statement_timeout")
    end
    assert two.join(15), "the second still waits"
    go.close
    assert one.join(15), "the first never finished"
    assert_equal [ :done, :done ], [ one.value, two.value ]
    assert_equal 0, asked.size, "the bank was asked again"
    ActiveRecord::Base.connection.clear_query_cache
  end

  def bought_once
    assert_equal [ [ "paid" ], 1, 10 * 60 ], [ PackagePurchase.pluck(:status), @bank.captured.size, CreditBatch.where(payer: @ann).sum(:minutes) ]
  end

  test "on hicoach.app: the page says a payment is still being checked, and the first buys the package once" do
    one, two = browser, browser
    pressed_twice(-> { one.post "/p/#{@link.display_code}/buy" }, -> { two.post "/p/#{@link.display_code}/buy" })
    assert_equal [ "http://www.example.com/p/#{@link.display_code}" ] * 2, [ one, two ].map { _1.response.location }
    assert_equal [ nil, STILL ], [ one, two ].map { _1.request.flash[:buy_error] }
    two.follow_redirect!
    assert_equal 200, two.response.status
    bought_once
  end

  test "the bank's form opened meanwhile says so too, and no second payment is opened" do
    one, two = browser, browser
    pressed_twice(-> { one.post "/p/#{@link.display_code}/buy" }, -> { two.post "/p/#{@link.display_code}/setup" })
    assert_equal [ 422, { "error" => STILL, "reload" => false } ], [ two.response.status, two.response.parsed_body ]
    bought_once
  end

  test "in the app: a refusal with a code of its own" do
    post "/api/v1/sessions", params: { email: @ann.email, password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))
    one, two = open_session, open_session
    buy = ->(phone) { -> { phone.post "/api/v1/student/package_links/#{@link.display_code}/buy", headers: headers, as: :json } }
    pressed_twice(buy.(one), buy.(two))
    assert_equal [ 409, { "error" => { "code" => "package_still_checked", "message" => STILL } } ], [ two.response.status, two.response.parsed_body ]
    assert_equal 200, one.response.status
    bought_once
  end
end
