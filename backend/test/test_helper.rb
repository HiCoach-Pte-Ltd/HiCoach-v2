ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Every test starts with no email sent. Rails empties the list only in mailer tests, so an email one
    # test sent was still there for the next test the same worker ran (seen in Import::V1::QuietTest).
    setup { ActionMailer::Base.deliveries.clear }

    # Add more helper methods to be used by all tests here...

    # Reads "YYYY-MM-DD HH:MM" as Singapore time, e.g. t("2026-12-12 09:00").
    def t(text)
      ActiveSupport::TimeZone["Asia/Singapore"].parse(text)
    end

    # Turns card payments on for the block, with Payments::Fake standing in for Airwallex.
    def with_payments
      fake = Payments::Fake.new
      Payments.gateway = fake
      yield fake
    ensure
      Payments.gateway = nil
    end

    # Turns place search on for the block, with Places::Fake standing in for Google.
    def with_places
      fake = Places::Fake.new
      Places.finder = fake
      yield fake
    ensure
      Places.finder = nil
    end

    # Turns Google Calendar on for the block, with GoogleCalendar::Fake standing in for Google.
    def with_google_calendar
      fake = GoogleCalendar::Fake.new
      GoogleCalendar.client = fake
      yield fake
    ensure
      GoogleCalendar.client = nil
    end

    # Lets distances be measured for the block, with Trips::Fake standing in for Google: every trip
    # is 7.2 km unless the fake is told otherwise.
    def with_trips
      fake = Trips::Fake.new
      Trips.meter = fake
      yield fake
    ensure
      Trips.meter = nil
    end

    # Turns NEA on for the block, with Rain::Fake::Nea standing in for it.
    def with_rain
      nea = Rain::Fake::Nea.new
      Rain.nea = nea
      yield nea
    ensure
      Rain.nea = nil
    end

    # Sends push for the block through a new Push::Fake, which lists what it was handed.
    def with_push
      was = Push.current
      fake = Push::Fake.new
      Push.current = fake
      yield fake
    ensure
      Push.current = was
    end

    # A phone signed in for a fixture user, as POST /api/v1/devices records it (PushDevices), on a
    # sign-in that runs out at exp.
    def give_phone(user, platform: "ios", allows_notifications: true, exp: 30.days.from_now)
      sign_in = AllowlistedJwt.create!(user: user, jti: SecureRandom.uuid, aud: "app", exp: exp)
      PushDevices.record(sign_in, token: "fcm-#{SecureRandom.hex(8)}", platform: platform, allows_notifications: allows_notifications,
                                  allows_alarm: false, app_version: "2.0.0 (41)")
    end

    # A saved card for a fixture user: Visa ending 4242, good until the end of 2030. Saving a card
    # makes the login a customer at Airwallex, so the user gets that id too.
    def give_card(user, **attributes)
      user.update!(airwallex_customer_id: "cus_#{SecureRandom.hex(4)}") unless user.airwallex_customer_id
      PaymentCard.create!({ user: user, consent_id: "cst_#{SecureRandom.hex(4)}", brand: "visa", last4: "4242",
                            expiry_month: 12, expiry_year: 2030 }.merge(attributes))
    end

    # Someone who paid monthly for a weekly class before monthly payments were taken out (spec, Group
    # classes, "Paying", 11 Dec 2026): the series gets its monthly price and the learner pays the rest of
    # this month, as joining monthly did. Returns the ClassMonth, or nil when nothing was paid (payments
    # off, or no class left this month). learner: the user's own when not given.
    def pay_monthly_as_before(group_class, user, learner: nil, price_cents: 18_000, now: Time.current)
      series = group_class.group_class_series
      unless series.monthly_price_cents
        series.update!(monthly_price_cents: price_cents)
        GroupClasses::ExtendWeekly.new(series, now: now).call
      end
      learner ||= Learner.find_by(user: user) || Learner.create!(user: user, name: user.name)
      month = CoachLock.with(series.coach_profile) do
        made = GroupClasses::PayMonth.open(series, learner: learner, payer: user, joining: true, now: now) if Payments.on?
        GroupClasses::PayMonth.give(series, learner, user, now: now) if made.nil?
        made
      end
      GroupClasses::PayMonth.new(month, now: now).call if month
      month
    end

    # Credit a fixture user has with Daniel for tennis, as if bought in a package. Lessons booked for
    # them afterwards reserve from it (Credits::Settle).
    def give_credit(user, minutes, expires_on: Date.new(2030, 1, 1), **attributes)
      CreditBatch.create!({ payer: user, coach_profile: coach_profiles(:daniel), sport: sports(:tennis), source: "package",
                            minutes: minutes, added_at: t("2026-12-01 10:00"), expires_on: expires_on }.merge(attributes))
    end

    # A confirmed one-off lesson with Daniel, for states the fixtures don't have (a 90-minute lesson,
    # a low rate, part paid with credits). The learner pays for themselves.
    def create_confirmed(learner:, starts_at:, ends_at:, rate_cents: 8000, reserved_credit_minutes: 0, **attributes)
      person = learners(learner)
      Lesson.create!({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: person,
                       payer: person.user, starts_at: starts_at, ends_at: ends_at, status: "confirmed",
                       created_via: "student_booking", rate_cents: rate_cents, cancellation_window_hours: 24,
                       reserved_credit_minutes: reserved_credit_minutes }.merge(attributes))
    end

    # A booking waiting for Daniel's answer, asked for on Fri 11 Dec unless created_at says otherwise.
    def create_request(learner:, starts_at:, ends_at:, created_at: t("2026-12-11 09:00"), **attributes)
      create_confirmed(learner: learner, starts_at: starts_at, ends_at: ends_at, status: "waiting_for_coach",
                       created_at: created_at, **attributes)
    end
  end
end

module ApiTestHelper
  # Signs a fixture user in with the test-only password and returns the API token.
  def sign_in(fixture_name, password: "correct-horse")
    post "/api/v1/sessions", params: { email: users(fixture_name).email, password: password }, as: :json
    response.parsed_body.fetch("token")
  end

  def bearer(token)
    { "Authorization" => "Bearer #{token}" }
  end

  # Signs a fixture user in and returns the headers to send: get "/api/v1/...", headers: auth(:daniel)
  def auth(fixture_name)
    bearer(sign_in(fixture_name))
  end
end

# The shape check for docs/api/examples/*.json: the API's answer must have the same keys and the
# same kinds of values as the example the app developers read. Ids and other values may differ.
module ExampleMatching
  EXAMPLES_DIR = Rails.root.join("..", "docs", "api", "examples")

  def assert_matches_example(file_name, actual)
    example = JSON.parse(EXAMPLES_DIR.join(file_name).read)
    problems = example_mismatches(example, actual, "$")
    assert_empty problems, "#{file_name} and the response differ:\n#{problems.join("\n")}"
  end

  private

  # null in the example matches any value; any other example value needs the same kind of value.
  # Every element of an array must match some element of the example array (an empty example
  # array matches any array).
  def example_mismatches(example, actual, path)
    case example
    when nil then []
    when Hash
      return [ "#{path}: expected an object, got #{actual.inspect}" ] unless actual.is_a?(Hash)

      missing = example.keys - actual.keys
      extra = actual.keys - example.keys
      problems = missing.map { "#{path}: missing key #{_1}" } + extra.map { "#{path}: unexpected key #{_1}" }
      problems + (example.keys & actual.keys).flat_map { |k| example_mismatches(example[k], actual[k], "#{path}.#{k}") }
    when Array
      return [ "#{path}: expected an array, got #{actual.inspect}" ] unless actual.is_a?(Array)
      return [] if example.empty?

      actual.each_with_index.flat_map do |element, i|
        next [] if example.any? { example_mismatches(_1, element, "#{path}[#{i}]").empty? }

        [ "#{path}[#{i}]: matches no element of the example array" ]
      end
    when true, false
      [ true, false ].include?(actual) ? [] : [ "#{path}: expected true or false, got #{actual.inspect}" ]
    when Integer, Float
      actual.is_a?(Numeric) ? [] : [ "#{path}: expected a number, got #{actual.inspect}" ]
    when String
      actual.is_a?(String) ? [] : [ "#{path}: expected a string, got #{actual.inspect}" ]
    end
  end
end

class ActionDispatch::IntegrationTest
  include ApiTestHelper
  include ExampleMatching
end
