require "test_helper"
require "support/at_once"

# Ann buys Mia's 10 hours of tennis for S$955. Airwallex takes the money and its answer is lost, so HiCoach tells her to try
# again. Whichever way she does, on hicoach.app or in the app, she pays once (Packages::Buy). Mia sent her the package
# twice, so she has two links for it. Tue 5 Jan 2027.
class PackagePaidOnceTest < ActionDispatch::IntegrationTest
  include AtOnce

  TRY_AGAIN = "Your card couldn't be checked right now. Try again in a minute.".freeze

  setup do
    @ann.update!(password: "correct-horse", whatsapp_number: "+6591239998")
    @package = Package.create!(coach_profile: @mia, sport: @tennis, hours: 10, price_cents: 95_500)
    @one, @two = link(1.minute.ago), link(Time.current)
  end

  def link(at, package: @package, payer: @ann) = PackageLink.create!(coach_profile: @mia, package: package, payer: payer, created_at: at)
  def purchases = PackagePurchase.where(payer: @ann)
  def hours(user = @ann) = CreditBatch.where(payer: user).sum(:minutes) / 60
  def told_mia = Notification.where(user: @mia.user, kind: "package_bought").count

  # Someone signed in to the app, on a phone of their own.
  def phone(user = @ann)
    open_session.tap do |s|
      s.post "/api/v1/sessions", params: { email: user.email, password: "correct-horse" }, as: :json
      s.instance_variable_set(:@headers, bearer(s.response.parsed_body.fetch("token")))
    end
  end

  def send_to(phone, path, **more)
    phone.post "/api/v1/student/#{path}", params: more, headers: phone.instance_variable_get(:@headers), as: :json
    phone.response.parsed_body
  end

  def buy(phone, link, **more) = send_to(phone, "package_links/#{link.display_code}/buy", **more)

  # She has said "Buy another" to the credit she still has of it (M257).
  def buy_another(phone, link, **more) = buy(phone, link, **yes_another(link.package, @ann), **more)

  def browser
    open_session.tap { _1.post "/auth/password", params: { email: @ann.email, password: "correct-horse", return_to: "/" } }
  end

  # Airwallex takes the money, once, and nobody hears.
  def answer_lost
    take, lost = @bank.method(:capture), false
    @bank.stub(:capture, lambda { |*args|
      take.call(*args)
      next if lost

      lost = true
      raise Payments::Unavailable, "the answer was lost"
    }) { yield }
    assert lost, "nothing was taken"
  end

  # The database hangs up once, as the credit is handed to the lessons already booked.
  def hung_up
    give, lost = Credits::TopUp.method(:call), false
    Credits::TopUp.stub(:call, lambda { |whose|
      unless lost
        lost = true
        ActiveRecord::Base.connection.execute("SELECT pg_terminate_backend(pg_backend_pid())")
      end
      give.call(whose)
    }) { yield }
  rescue ActiveRecord::ActiveRecordError
    nil # An error page.
  ensure
    assert lost, "it never hung up"
  end

  def first_press_unheard(link = @two)
    refused = nil
    answer_lost { refused = buy(phone, link).dig("error", "message") }
    assert_equal TRY_AGAIN, refused
    assert_equal [ [ [ "starting", nil ] ], 1 ], [ purchases.pluck(:status, :told_at), @bank.captured.size ]
  end

  # Now, and after the hourly job.
  def assert_paid_once(link)
    2.times do
      assert_equal [ 95_500 ], @bank.captured.map(&:last)
      assert_equal [ [ link.id, "paid", 95_500 ] ], purchases.where.not(status: "failed").pluck(:package_link_id, :status, :charged_cents)
      assert_equal [ 10, 1, 0 ], [ hours, told_mia, CardRefund.count ]
      travel 61.minutes
      PackageCreditsJob.perform_now
    end
  end

  test "through the same link, in the app and on hicoach.app" do
    first_press_unheard
    assert_match "You now have 10 h of tennis credit", buy(phone, @two)["notice"]
    browser.post "/p/#{@two.display_code}/buy"
    assert_paid_once @two
  end

  test "in the app, through the other link: it answers as bought, reads so afterwards, and the first is free again" do
    first_press_unheard
    again = phone
    answer = buy(again, @one, shown_cents: "95500")
    assert_match "You now have 10 h of tennis credit", answer["notice"]
    assert_equal "bought", answer.dig("package_link", "state")
    again.get "/api/v1/student/package_links/#{@one.display_code}", headers: again.instance_variable_get(:@headers)
    assert_equal "bought", again.response.parsed_body["state"]
    assert_equal [ @ann, nil ], [ @one.reload.claimed_by, @two.reload.claimed_by ]
    assert_paid_once @one
  end

  test "with the app started again, picking the package from Mia's page gives the other link" do
    first_press_unheard
    again = phone
    code = send_to(again, "coaches/#{@mia.slug}/packages/#{@package.id}/pick").fetch("code")
    assert_equal @one.display_code, code
    assert_match "You now have 10 h", buy(again, @one)["notice"]
    assert_paid_once @one
  end

  test "on hicoach.app, through the other link in another browser" do
    first_press_unheard
    other = browser
    other.post "/p/#{@one.display_code}/buy", params: { shown_cents: "95500" }
    other.follow_redirect!
    assert_includes other.response.body, "Your package is bought"
    assert_paid_once @one
  end

  test "Airwallex's message comes first: the other link still answers with what was paid" do
    first_press_unheard
    Packages::Buy.settle(purchases.sole, now: now)
    assert_equal [ "paid", nil ], purchases.pick(:status, :told_at)
    assert_match "You now have 10 h", buy(phone, @one)["notice"]
    assert_paid_once @one
  end

  test "the hourly job comes first" do
    first_press_unheard
    travel 61.minutes
    PackageCreditsJob.perform_now
    buy(phone, @one)
    assert_paid_once @one
  end

  test "the database hung up as the purchase was saved" do
    hung_up { buy(phone, @two) }
    assert_equal [ [ "starting" ], 1 ], [ purchases.pluck(:status), @bank.captured.size ]
    buy(phone, @one)
    assert_paid_once @one
  end

  test "the price went up meanwhile: she has it at the price she paid" do
    first_press_unheard
    @package.update!(price_cents: 99_900)
    buy(phone, @one, shown_cents: "99900")
    assert_paid_once @one
  end

  test "a promo code typed on the other link stays unused" do
    promo = PromoCode.create!(code: "SUMMER10", coach_profile: @mia, amount_off_cents: 4000, packages: true, created_by: @mia.user)
    first_press_unheard
    buy(phone, @one, promo_code: "SUMMER10", shown_cents: "91500")
    assert_empty PromoCodeUse.where(promo_code: promo)
    assert_paid_once @one
  end

  test "Airwallex can't say what became of the first payment: nothing is charged, and it says try again" do
    first_press_unheard
    @bank.stub(:intent, ->(*) { raise Payments::Unavailable, "down" }) do
      assert_equal TRY_AGAIN, buy(phone, @one).dig("error", "message")
    end
    buy(phone, @one)
    assert_paid_once @one
  end

  test "both links pressed at the same moment: the second waits, and is answered with the first" do
    in_bank, go, hold = Queue.new, gate, @bank.method(:confirm_hold)
    @bank.define_singleton_method(:confirm_hold) do |*args, **more|
      in_bank << true
      go.pop
      hold.call(*args, **more)
    end
    answers, pressed = Queue.new, now
    travel 1.second
    presses = [ @one, @two ].map do |link|
      on_its_own_connection { answers << Packages::Buy.new(PackageLink.find(link.id), ann, now: pressed).call.id }
    end
    in_bank.pop
    assert_empty in_bank, "the second waits for the first"
    2.times { go << true }
    presses.each(&:value)
    assert_equal purchases.sole.id, answers.pop
    assert_equal purchases.sole.id, answers.pop
    assert_paid_once purchases.sole.package_link
  end

  test "her phone stopped waiting for the first press, and she pressed the other link before it was answered" do
    began = now
    travel 20.seconds
    buy(phone, @two)
    assert_equal purchases.sole, Packages::Buy.new(@one, ann, now: began + 16.seconds).call
    assert_paid_once @one
  end

  test "the bank approves her form, her press on the other link takes the money, and the form then answers with it" do
    { "the app" => ->(id) { send_to(phone, "package_links/#{@two.display_code}/pay", intent_id: id)["notice"] },
      "hicoach.app" => ->(id) { browser.then { |b| b.post("/p/#{@two.display_code}/pay", params: { intent_id: id }, as: :json) && b.response.parsed_body["done"] } } }
      .each_with_index do |(where, finishes), i|
      @one, @two = link(1.minute.ago), link(now) if i.positive?
      open = Packages::Buy.new(@two, ann, now: now, **yes_another(@one.package, @ann)).start
      @bank.approve(open[:intent_id])
      buy(phone, @one, shown_cents: "95500")
      assert finishes.call(open[:intent_id]), where
      assert_equal [ i + 1, @two ], [ @bank.captured.size, purchases.find_by!(intent_id: open[:intent_id]).package_link ], where
      assert_equal "bought", PackageLinks::Page.new(@two.reload, ann, now: now).state.to_s, where
      travel 11.minutes
    end
  end

  test "two approved payments left open from before: one is taken and the other let go, now or by the hourly job" do
    [ false, true ].each_with_index do |down, i|
      @one, @two = link(1.minute.ago), link(now)
      first = Packages::Buy.new(@two, ann, now: now, **yes_another(@one.package, @ann)).start[:intent_id]
      old = purchases.find_by!(intent_id: first)
      old.update_columns(status: "failed")
      travel 1.second
      other = Packages::Buy.new(link(now), ann, now: now, **yes_another(@one.package, @ann)).start[:intent_id]
      old.update_columns(status: "starting")
      [ first, other ].each { @bank.approve(_1) }
      intent = @bank.method(:intent)
      @bank.stub(:intent, ->(id) { down && id == other ? raise(Payments::Unavailable, "down") : intent.call(id) }) { buy(phone, @one, shown_cents: "95500") }
      travel 61.minutes
      PackageCreditsJob.perform_now
      assert_equal [ i + 1, [] ], [ @bank.captured.size, @bank.held ]
    end
  end

  test "a purchase she was never told of and whose money has gone back doesn't answer her" do
    first_press_unheard
    Packages::Buy.settle(purchases.sole, now: now)
    CardRefund.create!(package_purchase: purchases.sole, amount_cents: 95_500, status: "done")
    travel 1.minute
    buy_another(phone, @one)
    assert_equal 2, @bank.captured.size
  end

  test "bought and answered, but her phone may never have shown it: the other link asks first, and her yes buys a second one" do
    travel_to t("2027-01-05 09:00:30")
    buy(phone, @two)
    travel 1.minute
    asked = [ buy(phone, @one), send_to(phone, "package_links/#{@one.display_code}/setup") ].map { _1["error"].values_at("code", "message") }
    assert_equal [ [ "package_have_some", "You just bought this package, at 9:00 am, and you have 10 h of it left. " \
                                          "Are you sure you want to buy another? Nothing has been taken." ] ] * 2, asked
    assert_equal [ 1, 10, 1 ], [ @bank.captured.size, hours, purchases.count ]

    buy_another(phone, @one)
    assert_equal [ [ 95_500, 95_500 ], 20, 2 ], [ @bank.captured.map(&:last), hours, told_mia ]
  end

  # M256. She has 2 hours for S$160, and Mia accepts lessons that take both: it renews while she has the page open.
  ALL_BOOKED = [ "2027-01-08 10:00", "2027-01-08 12:00" ].freeze

  def all_booked(accepted: true)
    two = Package.create!(coach_profile: @mia, sport: @tennis, hours: 2, price_cents: 16_000)
    first = Packages::Buy.new(link(now, package: two), ann, now: now).call
    travel 11.minutes
    ALL_BOOKED.each do |start|
      ask(ann, start)
      accept(ann, start) if accepted
    end
    [ first, Array.new(2) { link(now, package: two) } ]
  end

  test "it renewed by itself while she had the page open: in the app and on hicoach.app nothing more is taken" do
    first, (open,) = all_booked
    travel_to t("2027-01-05 09:20")
    RenewPackageJob.perform_now(first.id)
    assert_equal [ 16_000, 16_000 ], @bank.captured.map(&:last)

    travel 1.minute
    asks = "This package just renewed by itself, at 9:20 am, and you have 2 h of it left. Are you sure you want to buy another? Nothing has been taken."
    page = "/p/#{open.display_code}"
    assert_equal [ [ "package_have_some", asks ] ] * 2,
                 [ buy(phone, open), send_to(phone, "package_links/#{open.display_code}/setup") ].map { _1["error"].values_at("code", "message") }
    web = browser
    web.post "#{page}/buy"
    web.get page
    assert_includes CGI.unescapeHTML(web.response.body), asks
    web.post "#{page}/setup", as: :json
    assert_equal asks, web.response.parsed_body["error"]
    assert_equal 2, @bank.captured.size
  end

  def assert_one_more_paid
    2.times do
      assert_equal [ 16_000, 16_000 ], @bank.captured.map(&:last), "the first, and one more"
      assert_equal [ [], 4 ], [ @bank.held, hours ]
      travel 61.minutes
      PackageCreditsJob.perform_now
    end
  end

  test "she presses on both links as the renewal asks her card, and again once it is paid: nothing more is taken" do
    first, links = all_booked
    pressed = now
    press = ->(link) { assert_raises(Requests::Refused) { Packages::Buy.new(PackageLink.find(link.id), ann, now: pressed).call }.code }
    codes = []
    as_the_card_is_held(-> { RenewPackageJob.perform_now(first.id) }, -> { codes = links.map(&press) })
    assert_equal [ [ "package_renewing" ] * 2, [ "package_have_some" ] * 2 ], [ codes, links.map(&press) ]
    assert_one_more_paid
  end

  test "Mia accepts as her card is asked for the press on one link, and she presses the other: S$160 is taken once more" do
    first, links = all_booked(accepted: false)
    press = ->(link) { Packages::Buy.new(PackageLink.find(link.id), ann, now: now).call }
    as_the_card_is_held(-> { press.(links.first) }, lambda {
      ALL_BOOKED.each { accept(ann, _1) }
      begin
        RenewPackageJob.perform_now(first.id)
      rescue Payments::Unavailable
        nil # The hourly job tries again.
      end
      press.(links.last)
    })
    assert_one_more_paid
  end

  test "the money of the first went back: the other link buys at once" do
    buy(phone, @two)
    CardRefund.create!(package_purchase: purchases.sole, amount_cents: 95_500, status: "done")
    buy_another(phone, @one)
    assert_equal 2, @bank.captured.size
  end

  test "answered with the first, she presses once more on a fresh link: that is a second one" do
    first_press_unheard
    buy(phone, @one)
    travel 11.minutes
    buy_another(phone, @two)
    assert_equal [ 2, 20 ], [ @bank.captured.size, hours ]
  end

  test "23 hours later, never told: the other link answers with what she paid, and takes nothing" do
    first_press_unheard
    Packages::Buy.settle(purchases.sole, now: now)
    travel 23.hours
    assert_match "You now have 10 h of tennis credit", buy(phone, @one)["notice"]
    assert_equal [ 1, 10 ], [ @bank.captured.size, hours ]
  end

  test "a day later the other link buys, though she was never told" do
    first_press_unheard
    Packages::Buy.settle(purchases.sole, now: now)
    travel 25.hours
    buy_another(phone, @one)
    assert_equal [ 2, 20 ], [ @bank.captured.size, hours ]
  end

  test "another package, or another login, is another purchase" do
    first_press_unheard
    five = Package.create!(coach_profile: @mia, sport: @tennis, hours: 5, price_cents: 50_000)
    buy(phone, link(Time.current, package: five))
    @ben.update!(password: "correct-horse", whatsapp_number: "+6591239997")
    buy(phone(@ben), link(Time.current, payer: @ben))
    assert_equal [ 95_500, 50_000, 95_500 ], @bank.captured.map(&:last)
    assert_equal [ 5, 10 ], [ hours, hours(@ben) ]
  end

  test "a link that has closed is refused, and leaves the bank's form of the first alone" do
    open = Packages::Buy.new(@two, ann, now: now).start
    @one.update!(cancelled_at: now)
    assert_equal "package_link_closed", buy(phone, @one).dig("error", "code")
    @bank.approve(open[:intent_id])
    assert_predicate Packages::Buy.new(@two, ann, now: now).finish(open[:intent_id]), :paid?
    assert_paid_once @two
  end

  test "the bank approves the form of one link after she paid through the other: nothing is taken, and she isn't told to try again" do
    open = Packages::Buy.new(@two, ann, now: now).start
    buy(phone, @one)
    @bank.approve(open[:intent_id])
    bought = "You bought this package through another link, and you have the credit. Nothing more is taken."
    assert_equal bought, send_to(phone, "package_links/#{@two.display_code}/pay", intent_id: open[:intent_id]).dig("error", "message")
    web = browser
    web.post "/p/#{@two.display_code}/pay", params: { intent_id: open[:intent_id] }, as: :json
    assert_equal bought, web.response.parsed_body["error"]
    assert_empty @bank.held
    assert_paid_once @one
  end

  test "the bank's form open for one link is closed when she pays through the other, and its promo code is free for it" do
    PromoCode.create!(code: "SUMMER10", coach_profile: @mia, amount_off_cents: 4000, packages: true, created_by: @mia.user)
    open = Packages::Buy.new(@two, ann, now: now, promo_code: "SUMMER10").start
    buy(phone, @one, promo_code: "SUMMER10", shown_cents: "91500")
    assert_equal [ [ 91_500 ], "CANCELLED" ], [ @bank.captured.map(&:last), @bank.intent(open[:intent_id]).status ]
    assert_equal [ [ "other_link", @two.id ] ], purchases.where(status: "failed").pluck(:failure_code, :package_link_id)
  end
end
