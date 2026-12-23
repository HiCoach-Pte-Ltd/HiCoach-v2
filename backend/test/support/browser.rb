require "io/nonblock"
require "json"
require "tmpdir" # brings FileUtils

# The web pages in a real browser, for what their own scripts do (test/integration/web/page_scripts_test.rb). It starts
# the Chrome that is on the computer and answers everything a page asks for from the test itself, so there is no
# server, the clock is the test's and what the page did is there to look at. Nothing leaves the computer: an
# address that isn't the site's or Airwallex's form is refused here, and whatever Chrome asks for by itself goes to a
# proxy that isn't there.
class Browser
  SITE = "http://localhost".freeze
  # Seconds, only for what never comes: every wait ends as soon as it is there.
  PATIENCE = 60
  NAMES = %w[google-chrome google-chrome-stable chromium chromium-browser].freeze
  # Stands in for Airwallex's form: ready as soon as it is on the page, and says what the test tells it to
  # (bank_says).
  AIRWALLEX = "https://static.airwallex.com/components/sdk/v1/index.js".freeze
  FORM = <<~JS.freeze
    window.AirwallexComponentsSDK = {
      init: function () { return Promise.resolve(); },
      createElement: function (kind, options) {
        var told = {};
        window.bankForm = { intent: options.intent_id, say: function (what, detail) { told[what]({ detail: detail }); } };
        return Promise.resolve({
          mount: function () { setTimeout(function () { told.ready(); window.bankForm.ready = true; }); },
          on: function (what, tell) { told[what] = tell; },
          destroy: function () {}
        });
      }
    };
  JS

  def self.path = NAMES.lazy.flat_map { |name| ENV["PATH"].split(File::PATH_SEPARATOR).map { File.join(_1, name) } }.find { File.executable?(_1) }

  # Every request the pages sent, answered or not: [ "POST", "/daniel-reyes/book" ].
  attr_reader :sent

  # The block answers a request of the page's: given its method, address, headers and body, it gives the status,
  # headers and body. cookies: what the browser has from before, a sign-in.
  def initialize(cookies, &app)
    @app = app
    @sent, @waiting, @kept, @answers, @last = [], [], [], {}, 0
    @hold = @lose = nil
    @home = Dir.mktmpdir("browser")
    from_test, @to = IO.pipe
    @from, to_test = IO.pipe
    [ from_test, to_test ].each { _1.nonblock = false } # Ruby's pipes don't wait, and Chrome takes that for the end
    @pid = spawn(self.class.path, "--headless=new", "--remote-debugging-pipe", "--proxy-server=http://127.0.0.1:9", "--user-data-dir=#{@home}",
                 "--force-prefers-reduced-motion", "--no-first-run", "--no-sandbox", "--disable-gpu", "--disable-dev-shm-usage", "about:blank",
                 3 => from_test, 4 => to_test, :out => File::NULL, :err => File::NULL)
    [ from_test, to_test ].each(&:close)
    target = ask("Target.createTarget", url: "about:blank").fetch("targetId")
    @tab = ask("Target.attachToTarget", targetId: target, flatten: true).fetch("sessionId")
    ask("Fetch.enable", patterns: [ { urlPattern: "*" } ])
    cookies.each { |name, value| ask("Network.setCookie", name: name, value: value, url: SITE) }
  end

  def close
    ask("Browser.close")
    Process.wait(@pid)
  rescue IOError, Errno::EPIPE
    Process.wait(@pid)
  ensure
    [ @to, @from ].each(&:close)
    FileUtils.rm_rf(@home)
  end

  def open(path) = next_page { run("location.assign(#{"#{SITE}#{path}".to_json})") }
  def reload = next_page { run("location.reload()") }

  # The sign-in runs out: the cookies are gone.
  def forget_sign_in = ask("Network.clearBrowserCookies")

  # Does what the block does, and waits until the page it leads to is open.
  def next_page
    run("window.before = true")
    yield
    wait("the next page") { run("!window.before && document.readyState === 'complete'") }
  end

  # Presses with the mouse what a person can see and press.
  def press(css)
    wait("#{css} to press") { run("#{shown(css)} && !#{one(css)}.disabled") }
    @at = run("(function (it) { it.scrollIntoView({ block: 'center', behavior: 'instant' }); var box = it.getBoundingClientRect(); " \
              "return { x: box.x + box.width / 2, y: box.y + box.height / 2 }; })(#{one(css)})").transform_keys(&:to_sym)
    press_again
  end

  # The same place on the screen once more, whatever is there by now.
  def press_again = %w[mousePressed mouseReleased].each { ask("Input.dispatchMouseEvent", type: _1, button: "left", clickCount: 1, **@at) }

  # Types into a field, or picks in a list, as a person does.
  def type(css, text)
    run("(function (box) { box.value = #{text.to_json}; ['input', 'change'].forEach(function (what) { " \
        "box.dispatchEvent(new Event(what, { bubbles: true })); }); })(#{one(css)})")
  end

  def value(css) = run("#{one(css)}.value")
  def ticked?(css) = run("#{one(css)}.checked")
  def shown?(css) = run(shown(css))
  def words(css) = run("#{shown(css)} ? #{one(css)}.innerText.trim() : null")
  def wait_for(css, text) = wait("#{css} to say #{text.inspect}") { words(css)&.include?(text) }

  # The bank's part, on Airwallex's form.
  def bank_form
    wait("the bank's form") { run("Boolean(window.bankForm && window.bankForm.ready)") }
    run("window.bankForm.intent")
  end

  def bank_says(what, detail = nil) = run("window.bankForm.say(#{what.to_json}, #{detail.to_json})")

  # Requests of this kind get no answer until let_go. lose: HiCoach gets the next one, and its answer never arrives.
  def hold(method, path) = @hold = [ method, path ]
  def lose(method, path) = @lose = [ method, path ]

  def let_go
    @hold = nil
    @waiting.concat(@kept.slice!(0..))
  end

  # Waits for something on the page, answering what it asks for meanwhile.
  def wait(what)
    ends = now + PATIENCE
    until yield
      raise Minitest::Assertion, "Waited for #{what}: #{run('document.body.innerText')}" if now > ends

      read if @from.wait_readable(0.02)
    end
  end

  private

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  def one(css) = "document.querySelector(#{css.to_json})"
  def shown(css) = "Boolean(#{one(css)} && #{one(css)}.checkVisibility())"

  # nil while one page makes way for the next.
  def run(script) = ask("Runtime.evaluate", expression: script, returnByValue: true, userGesture: true).dig("result", "value")

  def ask(method, **params)
    id = @last += 1
    @to.write({ id: id, method: method, params: params, sessionId: (@tab unless method.start_with?("Target.", "Browser.")) }.compact.to_json, "\0")
    until @answers.key?(id)
      # Chrome can keep a question until the page that is on its way is there, so what that page asks for goes first.
      next answer(@waiting.shift) if method == "Runtime.evaluate" && @waiting.any?
      raise Minitest::Assertion, "Chrome doesn't answer #{method}: #{params}" unless @from.wait_readable(PATIENCE)

      read
    end
    @answers.delete(id)
  end

  def read
    said = JSON.parse(@from.gets("\0", chomp: true) || raise(IOError, "Chrome stopped"))
    if said["id"] then @answers[said["id"]] = said["result"] || {}
    elsif said["method"] == "Fetch.requestPaused"
      @waiting << said["params"]
      @sent << asked(said["params"])
    end
  end

  # A request's method and its address on the site.
  def asked(paused) = [ paused.dig("request", "method"), paused.dig("request", "url").delete_prefix(SITE) ]

  def answer(paused)
    id, request = paused.values_at("requestId", "request")
    return fulfill(id, 200, { "content-type" => "text/javascript" }, FORM) if request["url"].start_with?(AIRWALLEX)
    # Pictures and letters take their time and no test looks at them.
    return refuse(id) if !request["url"].start_with?("#{SITE}/") || %w[Image Font].include?(paused["resourceType"])

    this = asked(paused)
    return @kept << paused if this == @hold

    status, headers, body = @app.call(*this, request["headers"], request["postData"])
    return fulfill(id, status, headers, body) unless this == @lose

    @lose = nil
    refuse(id)
  end

  def refuse(id) = ask("Fetch.failRequest", requestId: id, errorReason: "ConnectionFailed")

  def fulfill(id, status, headers, body)
    ask("Fetch.fulfillRequest", requestId: id, responseCode: status, body: [ body ].pack("m0"),
                                responseHeaders: headers.flat_map { |name, value| Array(value).map { { name: name, value: _1.to_s } } })
  end
end
