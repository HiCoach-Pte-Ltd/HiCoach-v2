require "test_helper"
require "open3"
require "socket"

# What leaves for Sentry (config/initializers/crash_reports.rb). A server on this machine stands in for Sentry and
# keeps what it is sent, byte for byte.
class CrashReportsTest < ActiveSupport::TestCase
  # Everything a report may hold. A new version of Sentry's library that sends more fails here.
  EVENT = %w[contexts environment event_id exception fingerprint level platform sdk tags threads timestamp transaction transaction_info type]
  ERROR = %w[mechanism module stacktrace thread_id type value]
  FRAME = %w[abs_path filename function in_app lineno module]
  PRIVATE = [ "Mei Tan", "mei@example.sg", "+6591234567", "see you at court 3", "secret-token", "203.0.113.9", "User 41" ]

  class BadJob < ActiveJob::Base
    def perform(words) = raise(ArgumentError, "could not send #{words}")
  end

  class PageController < ActionController::Base
    def show
      cookies[:session] = params[:token]
      raise ArgumentError, "bad booking for #{params[:name]} #{params[:email]}"
    end
  end

  setup do
    @server = TCPServer.new("127.0.0.1", 0)
    @sent = Queue.new
    @listening = Thread.new { loop { answer(@server.accept) } }
    @subscribers = Rails.error.instance_variable_get(:@subscribers)
    @before = @subscribers.dup
  end

  teardown do
    @subscribers.replace(@before)
    Sentry.close if defined?(Sentry) && Sentry.initialized?
    @listening.kill
    @server.close
  end

  test "a caught problem reaches Sentry as its kind and its place in the code, with nothing about anybody" do
    CrashReports.start(dsn)
    event = report do
      raise KeyError, "no phone +6591234567 for Mei Tan"
    rescue KeyError
      begin
        raise ArgumentError, "mei@example.sg wrote: see you at court 3"
      rescue ArgumentError => e
        Rails.error.report(e, handled: true, context: { credit_not_paid_back: "User 41", token: "secret-token" })
      end
    end

    assert_equal %w[KeyError ArgumentError], event["exception"]["values"].map { _1["type"] }
    assert_equal [ nil, nil ], event["exception"]["values"].map { _1["value"] }
    assert_match(/crash_reports_test\.rb\z/, event["exception"]["values"].last["stacktrace"]["frames"].last["filename"])
    assert_equal "warning", event["level"]
    assert_equal "credit_not_paid_back, token", event["tags"]["about"]
    assert event["exception"]["values"].last["mechanism"]["handled"]
  end

  test "an error nobody caught in a request says which page, and nothing of the request" do
    CrashReports.start(dsn)
    app = ActionDispatch::Executor.new(PageController.action(:show), Rails.application.executor)
    env = Rack::MockRequest.env_for("/pay/secret-token?name=Mei+Tan&email=mei@example.sg&token=secret-token", method: "POST",
      input: "note=see+you+at+court+3", "REMOTE_ADDR" => "203.0.113.9", "HTTP_COOKIE" => "s=secret-token", "HTTP_AUTHORIZATION" => "Bearer secret-token")
    event = report { assert_raises(ArgumentError) { app.call(env) } }

    assert_equal "CrashReportsTest::PageController#show", event["transaction"]
    assert_equal "error", event["level"]
    assert_not event["exception"]["values"].last["mechanism"]["handled"]
  end

  test "an error nobody caught in a job says which job, and not what it was given" do
    CrashReports.start(dsn)
    event = report { assert_raises(ArgumentError) { ActiveJob::Base.execute(BadJob.new("mei@example.sg").serialize) } }

    assert_equal "CrashReportsTest::BadJob", event["transaction"]
  end

  test "words another part of the code hands to Sentry's library don't leave either" do
    CrashReports.start(dsn)
    report do
      Sentry.set_user(id: "User 41", email: "mei@example.sg", ip_address: "203.0.113.9")
      Sentry.set_extras(phone: "+6591234567")
      Sentry.set_context("chat", { text: "see you at court 3" })
      Sentry.add_breadcrumb(Sentry::Breadcrumb.new(message: "Mei Tan"))
      Rails.error.report(ArgumentError.new("x"), handled: true)
    end
  end

  test "an error that repeats is sent three times an hour, and the next one says how many were left out" do
    start_and_wait_for_each
    log = logged { 10.times { fail_with(KeyError) } }

    assert_equal 3, @sent.size
    assert_equal 10, log.scan("Error report: KeyError").size
    assert_equal 1, log.scan("Crash reports: enough sent this hour, so KeyError at").size
    assert_equal [ nil ], everything_received.map { _1.dig("tags", "left_out") }.uniq

    fail_with(ArgumentError)
    assert_equal %w[ArgumentError], everything_received.map { _1["exception"]["values"].last["type"] }

    travel 61.minutes
    2.times { fail_with(KeyError) }
    assert_equal [ 7, nil ], everything_received.map { _1.dig("tags", "left_out") }
  end

  test "the same kind of error in two places counts as two" do
    start_and_wait_for_each
    4.times { fail_with(KeyError) }
    4.times { Rails.error.report(KeyError.new("Mei Tan"), handled: true) }

    assert_equal 6, everything_received.size
  end

  test "all errors together are sent twenty times an hour" do
    start_and_wait_for_each
    kinds = [ KeyError, ArgumentError, TypeError, NameError, IndexError, RangeError, IOError, EncodingError ]
    log = logged { 3.times { kinds.each { |kind| fail_with(kind) } } }

    assert_equal 20, everything_received.size
    assert_equal 24, log.scan("Error report:").size

    travel 61.minutes
    fail_with(EncodingError)
    assert_equal [ 1 ], everything_received.map { _1.dig("tags", "left_out") }
  end

  test "nothing is started without an address, or with one that isn't Sentry's" do
    [ nil, "", "  " ].each { assert_nil CrashReports.start(_1) }
    CrashReports.start("not an address")

    assert_equal @before, @subscribers
  end

  test "the app starts without Sentry's library unless SENTRY_DSN is set, and with it reports" do
    ask = 'Rails.error.report(ArgumentError.new("mei@example.sg"), handled: true); print "library: #{defined?(Sentry).inspect}"'

    assert_includes run_app(ask, "SENTRY_DSN" => nil), "library: nil"
    assert_empty @sent
    assert_includes run_app(ask, "SENTRY_DSN" => dsn, "HICOACH_STAGING" => "1"), 'library: "constant"'
    assert_equal "staging", received["environment"]
  end

  private

  def dsn = "http://public@127.0.0.1:#{@server.addr[1]}/1"

  # Starts the reports and sends each one before going on, so that they can be counted.
  def start_and_wait_for_each
    CrashReports.start(dsn)
    Sentry.configuration.background_worker_threads = 0
  end

  # Always from the same line.
  def fail_with(kind) = Rails.error.report(kind.new("Mei Tan"), handled: true)

  def everything_received = Array.new(@sent.size) { received }

  def logged
    lines = StringIO.new
    logger = ActiveSupport::Logger.new(lines)
    Rails.logger.broadcast_to(logger)
    yield
    lines.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  def report
    yield
    received
  end

  # The one report that arrived, checked for anything it may not hold.
  def received
    body = @sent.pop(timeout: 10) or flunk "Nothing reached Sentry"
    PRIVATE.each { assert_not_includes body, _1 }
    header, item, event = body.lines.map { JSON.parse(_1) }
    assert_equal %w[dsn event_id sdk sent_at], header.keys.sort
    assert_equal "event", item["type"]
    assert_empty event.keys - EVENT
    assert_empty event["contexts"].keys - %w[os runtime]
    event["exception"]["values"].each do |error|
      assert_empty error.keys - ERROR
      assert_empty error["stacktrace"]["frames"].flat_map(&:keys).uniq - FRAME
    end
    event
  end

  def answer(socket)
    headers = {}
    while (line = socket.gets.to_s.chomp).present?
      name, value = line.split(": ", 2)
      headers[name.downcase] = value
    end
    body = socket.read(headers["content-length"].to_i)
    @sent << (headers["content-encoding"] == "gzip" ? Zlib.gunzip(body) : body)
    socket.write "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
  ensure
    socket.close
  end

  def run_app(ruby, env)
    out, status = Open3.capture2e(env, Rails.root.join("bin/rails").to_s, "runner", ruby)
    assert status.success?, out
    out
  end
end
