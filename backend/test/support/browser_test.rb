require "test_helper"
require "action_dispatch/system_test_case"

# Tests that press the web pages in a real Chrome, for what the pages' own scripts do. Rails' own browser tests
# (Capybara and Selenium), kept under test/integration because "bin/rails test" leaves test/system out. Only localhost is
# reached: InBetween stands in for Airwallex and Google, and Chrome has no way to any other address.
class BrowserTest < ActionDispatch::SystemTestCase
  PROGRAMS = %w[google-chrome chromedriver].map { |name| ENV["PATH"].split(File::PATH_SEPARATOR).map { File.join(_1, name) }.find { File.executable?(_1) } }
  # Seconds, for what never comes: every wait ends as soon as it is there.
  PATIENCE = 20

  # Between Chrome and the app: hands the pages stand-ins for Airwallex's and Google's scripts, keeps what was asked, and
  # keeps an answer back or loses it on the way. empty: every stand-in is an empty script, as some ad blockers give.
  class InBetween
    # Airwallex's form: ready once it is on the page, and says what the test tells it to (BrowserTest#bank_says).
    AIRWALLEX = <<~JS.freeze
      window.AirwallexComponentsSDK = {
        init: function () { return Promise.resolve(); },
        createElement: function (kind, options) {
          var told = {}, form = document.createElement("p");
          form.id = "bank-form";
          form.textContent = options.intent_id;
          window.bankSays = function (what, detail) { told[what]({ detail: detail }); };
          return Promise.resolve({
            mount: function (id) { setTimeout(function () { document.getElementById(id).append(form); told.ready(); }); },
            on: function (what, tell) { told[what] = tell; },
            destroy: function () { form.remove(); }
          });
        }
      };
    JS
    # Google's button, which tells the page who pressed it.
    GOOGLE = <<~JS.freeze
      window.google = {};
      document.querySelectorAll(".g_id_signin").forEach(function (place) {
        var button = document.createElement("button");
        button.type = "button";
        button.style = "width: 100%; height: 100%";
        button.onclick = function () { window[document.getElementById("g_id_onload").dataset.callback]({ credential: "from-google" }); };
        place.append(button);
      });
    JS
    # Apple's sign-in, whose second window is closed at once.
    APPLE = <<~JS.freeze
      window.AppleID = { auth: { init: function () {}, signIn: function () { window.open("/robots.txt"); return Promise.reject(); } } };
    JS
    SCRIPTS = { "https://static.airwallex.com/components/sdk/v1/index.js" => [ "/stand-in/airwallex.js", AIRWALLEX ],
                "https://accounts.google.com/gsi/client" => [ "/stand-in/google.js", GOOGLE ],
                "https://appleid.cdn-apple.com/appleauth/static/jsapi/appleid/1/en_US/appleid.auth.js" => [ "/stand-in/apple.js", APPLE ] }.freeze

    # Where a page sends a file, with a store that says so (MediaStore).
    BUCKET = "/stand-in/bucket/".freeze

    attr_reader :sent
    attr_accessor :hold, :lose, :google_blocked, :empty

    def initialize(app) = @app = app

    def start
      @sent = Queue.new
      @kept = Queue.new
      @hold = @lose = @google_blocked = @empty = nil
    end

    # Every request that was kept back goes on, and none is kept from now on.
    def let_go = @kept.close

    def call(env)
      _, script = SCRIPTS.values.assoc(env["PATH_INFO"])
      return [ 200, { "content-type" => "text/javascript" }, [ @empty ? "" : script ] ] if script

      asked = env.values_at("REQUEST_METHOD", "PATH_INFO").join(" ")
      @sent << asked
      @kept.pop if asked == @hold
      return keep_file(env) if env["PATH_INFO"].start_with?(BUCKET)

      status, headers, body = @app.call(env.except("HTTP_ACCEPT_ENCODING")) # not packed, for with_stand_ins
      if asked == @lose
        @lose = nil
        return cut_off(env)
      end
      return [ status, headers, body ] unless headers["content-type"].to_s.start_with?("text/html")

      [ status, headers.except("content-length"), [ with_stand_ins(body) ] ]
    end

    private

    def with_stand_ins(body)
      page = +""
      body.each { page << _1 }
      body.close if body.respond_to?(:close)
      SCRIPTS.each { |address, (path, _)| page.gsub!(address, path) unless @google_blocked && path.include?("google") }
      page
    end

    def keep_file(env)
      MediaStore.current.write(env["PATH_INFO"].delete_prefix(BUCKET), env["rack.input"].read, content_type: env["CONTENT_TYPE"])
      [ 200, {}, [] ]
    end

    # HiCoach did what was asked, and its answer breaks off on the way.
    def cut_off(env)
      line = env["rack.hijack"].call
      line.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 100\r\n\r\n{")
      line.close
      [ 200, {}, [] ]
    end
  end

  if PROGRAMS.all?
    ENV["SE_CHROMEDRIVER"] ||= PROGRAMS.last # else Selenium looks for one on the internet
    ActionDispatch::SystemTesting::Server.silence_puma = true
    Capybara.server = :puma, { Silent: true }
    Capybara.app = BETWEEN = InBetween.new(Capybara.app)
    driven_by :selenium, using: :headless_chrome, screen_size: [ 390, 844 ] do |chrome|
      chrome.binary = PROGRAMS.first
      # A press doesn't wait for the page it leads to, so that a second one can come before it.
      chrome.page_load_strategy = "none"
      %w[--no-sandbox --disable-dev-shm-usage --force-prefers-reduced-motion --disable-background-networking].each { chrome.add_argument(_1) }
      # Every address but this computer's own goes to a proxy that isn't there.
      chrome.add_argument("--proxy-server=http://127.0.0.1:9")
    end
  end

  setup do
    if PROGRAMS.any?(&:nil?)
      # GitHub's machines have both: were one gone, these tests must not go quiet.
      ENV["CI"] ? flunk("Chrome or ChromeDriver is missing, so the pages' scripts weren't tried.") : skip("No Chrome and ChromeDriver on this computer")
    end
    Capybara.default_max_wait_time = PATIENCE
    BETWEEN.start
    # As on the site: a page is refused once its sign-in has run out.
    ActionController::Base.allow_forgery_protection = true
  end

  # What is kept back goes on first: Capybara waits for it. Then this test's Chrome closes, and the next has one of its own,
  # as Capybara's way to empty one fails with Chrome 159 ("* is not a valid URL").
  def before_teardown
    BETWEEN.let_go if PROGRAMS.all?
    super # the picture of a page whose test failed
    Capybara.current_session.quit if PROGRAMS.all?
    ActionController::Base.allow_forgery_protection = false
  end

  def between = BETWEEN

  # How often the pages sent this: "POST /daniel-reyes/book".
  def times_sent(asked) = Array.new(between.sent.size) { between.sent.pop.tap { |one| between.sent << one } }.count(asked)

  def wait_until(what)
    ends = Process.clock_gettime(Process::CLOCK_MONOTONIC) + PATIENCE
    until yield
      flunk("Waited for #{what}") if Process.clock_gettime(Process::CLOCK_MONOTONIC) > ends
      sleep 0.01
    end
  end

  # Does what the block does, and waits until the page it leads to is there.
  def next_page
    execute_script("window.before = true")
    yield
    wait_until("the next page") { evaluate_script("!window.before && document.readyState === 'complete'") }
  end

  def open_page(path) = next_page { visit(path) }

  # Presses a button and, before the page it leads to has come, once more. Gives what was sent. Chrome answers no test while
  # a page is on its way, so the page itself presses the second time, and says when it has.
  def press_twice(css, asked)
    between.hold = asked
    execute_script(<<~JS, find(css))
      var button = arguments[0];
      button.addEventListener("click", function () {
        setTimeout(function () { button.click(); fetch("/stand-in/pressed-again"); }, 500);
      }, { once: true });
    JS
    next_page do
      find(css).click
      wait_until("both presses") { times_sent("GET /stand-in/pressed-again") == 1 }
      between.let_go
    end
    times_sent(asked)
  end

  # Airwallex's payment that the form on the page is for.
  def bank_form = find("#bank-form").text
  def bank_says(what, detail = nil) = execute_script("window.bankSays(arguments[0], arguments[1])", what, detail)

  # Presses what is on the screen there, see-through or not.
  def press_place(css) = page.driver.browser.action.move_to(find(css).native).click.perform

  # Signs in without the pages: who is signed in is a cookie.
  def signed_in(user)
    session = ActionDispatch::Integration::Session.new(Rails.application)
    token = session.get("/#{coach_profiles(:daniel).slug}") && Nokogiri::HTML(session.response.body).at_css("meta[name=csrf-token]")["content"]
    session.post("/auth/password", params: { email: user.email, password: "correct-horse", authenticity_token: token })
    take_over(session)
  end

  # Chrome goes on with what this test session is signed in to.
  def take_over(session)
    visit("/robots.txt")
    session.cookies.to_hash.each { |name, value| page.driver.browser.manage.add_cookie(name: name, value: CGI.escape(value)) }
  end
end
