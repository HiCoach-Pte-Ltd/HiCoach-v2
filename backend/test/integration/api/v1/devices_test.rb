require "test_helper"

# The phone a sign-in uses, for push notices (slice 8, piece 1; spec, Notifications, "Slice 8's
# choices": a phone belongs to one sign-in).
class Api::V1::DevicesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  TOKEN = "fcm-token-made-up-#{'x' * 140}".freeze
  PHONE = { token: TOKEN, platform: "android", allows_notifications: true, allows_alarm: false, app_version: "2.0.0 (41)" }.freeze

  def record(token, **phone)
    post "/api/v1/devices", params: PHONE.merge(phone), headers: bearer(token), as: :json
  end

  def remove(token, push_token = TOKEN)
    delete "/api/v1/devices", params: { token: push_token }, headers: bearer(token), as: :json
  end

  def phones_of(name) = PushDevice.where(user: users(name))

  def assert_error(status, code)
    assert_equal [ status, code ], [ response.status, response.parsed_body.dig("error", "code") ]
  end

  test "records the phone of this sign-in, and the answer never repeats the token" do
    token = sign_in(:lisa)
    travel_to(t("2026-12-13 09:00")) { record(token) }

    assert_response :ok
    assert_equal({ "platform" => "android", "allows_notifications" => true, "allows_alarm" => false, "app_version" => "2.0.0 (41)",
                   "last_seen_at" => "2026-12-13T09:00:00.000+08:00" }, response.parsed_body["device"])
    assert_not_includes response.body, TOKEN
    phone = phones_of(:lisa).sole
    assert_equal [ TOKEN, users(:lisa).allowlisted_jwts.sole.id ], [ phone.token, phone.allowlisted_jwt_id ]
  end

  test "the same request twice keeps one phone, and a later one updates it" do
    token = sign_in(:lisa)
    record(token)
    first = response.parsed_body
    record(token)
    assert_equal [ 200, first["device"].except("last_seen_at") ], [ response.status, response.parsed_body["device"].except("last_seen_at") ]

    record(token, allows_notifications: false, allows_alarm: true, app_version: "2.0.1")

    assert_equal [ [ false, true, "2.0.1" ] ], phones_of(:lisa).pluck(:allows_notifications, :allows_alarm, :app_version)
  end

  test "a sign-in that ends while its phone is being recorded is told to sign in, and no phone is kept" do
    token = sign_in(:lisa)
    real = PushDevices.method(:record)
    signed_out_meanwhile = lambda do |sign_in, **phone|
      AllowlistedJwt.where(id: sign_in.id).delete_all
      real.call(sign_in, **phone)
    end
    PushDevices.stub(:record, signed_out_meanwhile) { record(token) }

    assert_error 401, "unauthorized"
    assert_empty phones_of(:lisa)
  end

  test "a new token from the same sign-in takes the old one's place" do
    token = sign_in(:lisa)
    record(token)
    record(token, token: "#{TOKEN}-new")

    assert_equal [ "#{TOKEN}-new" ], phones_of(:lisa).pluck(:token)
  end

  test "each sign-in has its own phone" do
    record(sign_in(:lisa))
    record(sign_in(:lisa), token: "#{TOKEN}-ipad", platform: "ios")

    assert_equal %w[android ios], phones_of(:lisa).order(:platform).pluck(:platform)
  end

  test "a token another login holds moves to this one" do
    record(sign_in(:lisa))
    record(sign_in(:daniel))

    assert_response :ok
    assert_empty phones_of(:lisa)
    assert_equal [ TOKEN ], phones_of(:daniel).pluck(:token)
  end

  test "a login removes its own phone; a second removal is not found" do
    token = sign_in(:lisa)
    record(token)

    remove(token)
    assert_response :no_content
    assert_empty phones_of(:lisa)

    remove(token)
    assert_error 404, "not_found"
  end

  test "a login can remove the phone of its other sign-in" do
    record(sign_in(:lisa))
    remove(sign_in(:lisa))

    assert_response :no_content
    assert_empty phones_of(:lisa)
  end

  test "nobody can remove someone else's phone, and an unknown token is not found the same way" do
    record(sign_in(:lisa))
    daniel = sign_in(:daniel)

    remove(daniel)
    stranger = [ response.status, response.parsed_body ]
    remove(daniel, "never-seen-token")

    assert_equal [ 404, "not_found" ], [ stranger.first, stranger.last.dig("error", "code") ]
    assert_equal stranger, [ response.status, response.parsed_body ]
    assert_not_includes response.body, TOKEN
    assert_equal 1, phones_of(:lisa).count
  end

  test "signing out leaves no phone" do
    token = sign_in(:lisa)
    record(token)

    delete "/api/v1/session", headers: bearer(token)

    assert_response :no_content
    assert_empty PushDevice.all
  end

  test "switching the account off leaves no phone" do
    record(sign_in(:lisa))

    Admin::AccountSwitches.off(users(:lisa), reason: "Asked to be shut out", by: users(:nina), now: Time.current)

    assert_empty PushDevice.all
  end

  test "a new password leaves no phone" do
    record(sign_in(:daniel))
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: users(:daniel).email }, as: :json }
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]

    post "/api/v1/password_resets/finish", params: { email: users(:daniel).email, code: code, password: "new-horse-battery" }, as: :json

    assert_response :created
    assert_empty PushDevice.all
  end

  test "deleting sign-ins without callbacks removes their phones, by the database's cascade" do
    record(sign_in(:lisa))
    record(sign_in(:daniel), token: "#{TOKEN}-daniel")

    users(:lisa).allowlisted_jwts.delete_all

    assert_equal [ "#{TOKEN}-daniel" ], PushDevice.pluck(:token)
  end

  test "the daily sweep ends sign-ins whose 30 days have run out, and their phones with them" do
    travel_to(t("2026-11-10 09:00")) { record(sign_in(:lisa)) }
    travel_to(t("2026-12-01 09:00")) { record(sign_in(:daniel), token: "#{TOKEN}-daniel") }

    travel_to(t("2026-12-10 09:01")) { AllowlistedJwt.sweep }

    assert_empty users(:lisa).allowlisted_jwts
    assert_equal [ "#{TOKEN}-daniel" ], PushDevice.pluck(:token)
  end

  test "the sweep runs every day in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      assert_equal({ "command" => "AllowlistedJwt.sweep", "schedule" => "11 3 * * * Asia/Singapore" }, config.fetch(env).fetch("clear_ended_sign_ins"))
    end
  end

  test "input the app should never send is refused, says what is wrong without the token, and saves nothing" do
    token = sign_in(:lisa)
    {
      { token: nil } => "token",
      { token: "" } => "token",
      { token: "has a space" } => "token",
      { token: "x" * 4097 } => "token",
      { token: { "a" => "b" } } => "token",
      { platform: "windows" } => "platform",
      { platform: nil } => "platform",
      { allows_notifications: "true" } => "allows_notifications",
      { allows_notifications: nil } => "allows_notifications",
      { allows_alarm: 1 } => "allows_alarm",
      { app_version: "1" * 41 } => "app_version",
      { app_version: nil } => "app_version"
    }.each do |bad, field|
      record(token, **bad)
      assert_error 422, "invalid_device"
      assert_match(/#{field == 'token' ? 'push token' : field}/, response.parsed_body.dig("error", "message"), bad.inspect)
      assert_not_includes response.body, "has a space"
    end
    assert_empty PushDevice.all
  end

  test "removing needs the token as text" do
    token = sign_in(:lisa)
    remove(token, nil)
    assert_error 400, "bad_request"
    remove(token, { "a" => "b" })
    assert_error 400, "bad_request"
  end

  test "signed out, both are refused" do
    post "/api/v1/devices", params: PHONE, as: :json
    assert_error 401, "unauthorized"
    delete "/api/v1/devices", params: { token: TOKEN }, as: :json
    assert_error 401, "unauthorized"

    token = sign_in(:lisa)
    delete "/api/v1/session", headers: bearer(token)
    record(token)
    assert_error 401, "unauthorized"
    assert_empty PushDevice.all
  end

  test "the logs hide the push token" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "token" => "[FILTERED]", "platform" => "ios" }, filter.filter("token" => TOKEN, "platform" => "ios"))
  end
end
