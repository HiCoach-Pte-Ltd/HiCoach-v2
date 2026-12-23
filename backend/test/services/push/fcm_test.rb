require "test_helper"

# What HiCoach sends Firebase and how it reads the answers. No request leaves the test: http is a list
# of prepared answers, and the sign-in is a made-up one.
class Push::FcmTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  Signed = Struct.new(:token) do
    def apply(headers) = headers.merge(authorization: "Bearer #{token}")
  end

  # Cloud Run's metadata server didn't answer.
  class NoSignIn
    def apply(_headers) = raise(Signet::AuthorizationError, "no metadata server")
  end

  setup do
    @requests = []
    @replies = []
    @fcm = Push::Fcm.new(project: "hicoach-test", http: method(:answer), credentials: Signed.new("access-1"))
    @phone = give_phone(users(:daniel))
  end

  def answer(request)
    @requests << request
    reply = @replies.shift || flunk("a request nobody expected: #{request.path}")
    reply.is_a?(Exception) ? raise(reply) : reply
  end

  def reply(code, body)
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body.is_a?(String) ? body : body.to_json)
    response
  end

  def fcm_error(code, status, message, details = [])
    { error: { code: code, status: status, message: message, details: details } }
  end

  def push_message(alarm:, expires_at: 24.hours.from_now)
    Push::Message.new(kind: "booking_requested", title: "Booking request", body: "Marcus Tan asked for a lesson.",
                      address: "/schedule?show=requests", alarm: alarm, channel: "requests", expires_at: expires_at)
  end

  # A push of 24 hours sent now is kept until then.
  def kept(for_time = 24.hours) = for_time.from_now.to_i.to_s

  test "one message to the phone's token, signed in as the server, with the words, the address, the login, the channel and the notification sound" do
    @replies.push(reply(200, name: "projects/hicoach-test/messages/0:1"))

    result = @fcm.deliver(@phone, push_message(alarm: false))

    assert_equal [ "sent", "projects/hicoach-test/messages/0:1", false, false ], [ result.outcome, result.answer, result.gone, result.again ]
    request = @requests.sole
    assert_equal [ "POST", "fcm.googleapis.com", "/v1/projects/hicoach-test/messages:send" ], [ request.method, request.uri.host, request.path ]
    assert_equal "Bearer access-1", request["Authorization"]
    assert_equal({ "message" => { "token" => @phone.token,
                                  "notification" => { "title" => "Booking request", "body" => "Marcus Tan asked for a lesson." },
                                  "data" => { "kind" => "booking_requested", "address" => "/schedule?show=requests", "alarm" => "false",
                                              "channel" => "requests", "user" => users(:daniel).id },
                                  "android" => { "ttl" => "86400s", "notification" => { "channel_id" => "requests" } },
                                  "apns" => { "headers" => { "apns-expiration" => kept }, "payload" => { "aps" => { "sound" => "default" } } } } }, JSON.parse(request.body))
  end

  test "an alarm is a time-sensitive notification on an iPhone" do
    @replies.push(reply(200, name: "projects/hicoach-test/messages/0:2"))

    @fcm.deliver(@phone, push_message(alarm: true))

    sent = JSON.parse(@requests.sole.body).fetch("message")
    assert_equal({ "title" => "Booking request", "body" => "Marcus Tan asked for a lesson." }, sent["notification"])
    assert_equal({ "sound" => "default", "interruption-level" => "time-sensitive" }, sent.dig("apns", "payload", "aps"))
    assert_equal "true", sent.dig("data", "alarm")
  end

  test "on Android an alarm is data-only, high priority and kept an hour, with everything the app shows in data; an ordinary push stays a notification" do
    android = give_phone(users(:daniel), platform: "android")
    @replies.push(reply(200, name: "projects/hicoach-test/messages/0:5"), reply(200, name: "projects/hicoach-test/messages/0:6"))

    @fcm.deliver(android, push_message(alarm: true))
    @fcm.deliver(android, push_message(alarm: false))

    alarm, ordinary = @requests.map { JSON.parse(_1.body).fetch("message") }
    assert_equal({ "token" => android.token,
                   "data" => { "kind" => "booking_requested", "address" => "/schedule?show=requests", "alarm" => "true",
                               "channel" => "requests", "user" => users(:daniel).id, "title" => "Booking request",
                               "body" => "Marcus Tan asked for a lesson." },
                   "android" => { "priority" => "high", "ttl" => "3600s" } }, alarm)
    assert_equal({ "title" => "Booking request", "body" => "Marcus Tan asked for a lesson." }, ordinary["notification"])
    assert_equal({ "ttl" => "86400s", "notification" => { "channel_id" => "requests" } }, ordinary["android"])
    assert_equal "false", ordinary.dig("data", "alarm")
  end

  test "a chat message keeps one notice for its chat on the phone, and says which chat it is; a notice's push doesn't" do
    chat = "7d1f5a62-3c1e-4c2b-9a51-2f0f4c9b1e11"
    @replies.push(reply(200, name: "projects/hicoach-test/messages/0:3"), reply(200, name: "projects/hicoach-test/messages/0:4"))

    @fcm.deliver(@phone, Push::Message.new(kind: "chat_message", title: "Lisa Moh", body: "See you at 9?",
                                           address: "/messages/chat/#{chat}", alarm: false, channel: "messages", expires_at: 2.hours.from_now, chat: chat))
    @fcm.deliver(@phone, push_message(alarm: false))

    sent, notice = @requests.map { JSON.parse(_1.body).fetch("message") }
    assert_equal({ "kind" => "chat_message", "address" => "/messages/chat/#{chat}", "alarm" => "false", "channel" => "messages",
                   "user" => users(:daniel).id, "conversation" => chat }, sent["data"])
    assert_equal({ "ttl" => "7200s", "notification" => { "channel_id" => "messages", "tag" => "chat-#{chat}" } }, sent["android"])
    assert_equal({ "headers" => { "apns-expiration" => kept(2.hours), "apns-collapse-id" => "chat-#{chat}" },
                   "payload" => { "aps" => { "sound" => "default", "thread-id" => "chat-#{chat}" } } }, sent["apns"])
    assert_operator "chat-#{chat}".bytesize, :<=, 64, "Apple takes an apns-collapse-id of 64 bytes at most"
    assert_not notice["data"].key?("conversation")
    assert_equal({ "ttl" => "86400s", "notification" => { "channel_id" => "requests" } }, notice["android"])
    assert_equal({ "headers" => { "apns-expiration" => kept }, "payload" => { "aps" => { "sound" => "default" } } }, notice["apns"])
  end

  test "a push is kept for a phone that is off until it stops being useful, an alarm an hour at most, and nothing past Firebase's 28 days" do
    android = give_phone(users(:daniel), platform: "android")
    { [ false, 3.days ] => 3.days, [ false, 40.days ] => 28.days, [ true, 3.days ] => 1.hour, [ true, 20.minutes ] => 20.minutes }.each do |(alarm, useful), kept_for|
      [ @phone, android ].each do |phone|
        @replies.push(reply(200, name: "projects/hicoach-test/messages/0:8"))
        @fcm.deliver(phone, push_message(alarm: alarm, expires_at: useful.from_now))
      end
      iphone, other = @requests.last(2).map { JSON.parse(_1.body).fetch("message") }
      assert_equal kept(kept_for), iphone.dig("apns", "headers", "apns-expiration"), "alarm #{alarm}, useful #{useful.inspect}"
      assert_equal "#{kept_for.to_i}s", other.dig("android", "ttl"), "alarm #{alarm}, useful #{useful.inspect}"
    end
  end

  test "a notice's push says which notice it is, and shows once on the phone when it is sent twice" do
    id = "3f0c2f0e-6d0b-4a51-8f0a-1c2d3e4f5a6b"
    android = give_phone(users(:daniel), platform: "android")
    @replies.push(*Array.new(3) { reply(200, name: "projects/hicoach-test/messages/0:7") })

    @fcm.deliver(@phone, push_message(alarm: false).with(notice: id))
    @fcm.deliver(android, push_message(alarm: true).with(notice: id))
    @fcm.deliver(@phone, push_message(alarm: false))

    sent, alarm, other = @requests.map { JSON.parse(_1.body).fetch("message") }
    assert_equal [ id, id, nil ], [ sent, alarm, other ].map { _1.dig("data", "notice") }
    assert_equal "notice-#{id}", sent.dig("android", "notification", "tag")
    assert_equal "notice-#{id}", sent.dig("apns", "headers", "apns-collapse-id")
    assert_nil sent.dig("apns", "payload", "aps", "thread-id")
  end

  test "a notice's push says which notice it is, and shows once on the phone when it is sent twice" do
    id = "3f0c2f0e-6d0b-4a51-8f0a-1c2d3e4f5a6b"
    android = give_phone(users(:daniel), platform: "android")
    @replies.push(*Array.new(3) { reply(200, name: "projects/hicoach-test/messages/0:7") })

    @fcm.deliver(@phone, push_message(alarm: false).with(notice: id))
    @fcm.deliver(android, push_message(alarm: true).with(notice: id))
    @fcm.deliver(@phone, push_message(alarm: false))

    sent, alarm, other = @requests.map { JSON.parse(_1.body).fetch("message") }
    assert_equal [ id, id, nil ], [ sent, alarm, other ].map { _1.dig("data", "notice") }
    assert_equal "notice-#{id}", sent.dig("android", "notification", "tag")
    assert_equal({ "apns-collapse-id" => "notice-#{id}" }, sent.dig("apns", "headers"))
    assert_nil sent.dig("apns", "payload", "aps", "thread-id")
  end

  test "a phone Firebase calls unregistered, or whose token it calls invalid, is gone" do
    unregistered = fcm_error(404, "NOT_FOUND", "Requested entity was not found.",
                             [ { "@type" => "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: "UNREGISTERED" } ])
    invalid = fcm_error(400, "INVALID_ARGUMENT", "The registration token is not a valid FCM registration token",
                        [ { "@type" => "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: "INVALID_ARGUMENT" },
                          { "@type" => "type.googleapis.com/google.rpc.BadRequest",
                            fieldViolations: [ { field: "message.token", description: "Invalid registration token" } ] } ])
    @replies.push(reply(404, unregistered), reply(400, invalid))

    first = @fcm.deliver(@phone, push_message(alarm: false))
    second = @fcm.deliver(@phone, push_message(alarm: false))

    assert_equal [ "failed", "404 UNREGISTERED Requested entity was not found.", true, false ],
                 [ first.outcome, first.answer, first.gone, first.again ]
    assert_equal [ "failed", true, false ], [ second.outcome, second.gone, second.again ]
  end

  test "a wrong project or a switched-off API (a bare 404), or an answer that isn't an object, keeps the phone" do
    @replies.push(reply(404, fcm_error(404, "NOT_FOUND", "Requested entity was not found.")), reply(502, []))

    missing = @fcm.deliver(@phone, push_message(alarm: false))
    odd = @fcm.deliver(@phone, push_message(alarm: false))

    assert_equal [ "failed", false, false ], [ missing.outcome, missing.gone, missing.again ]
    assert_equal [ "failed", false, true ], [ odd.outcome, odd.gone, odd.again ]
  end

  test "a message Firebase refuses for another reason keeps the phone and isn't tried again" do
    @replies.push(reply(400, fcm_error(400, "INVALID_ARGUMENT", "Invalid value at 'message.data'",
                                       [ { "@type" => "type.googleapis.com/google.rpc.BadRequest",
                                           fieldViolations: [ { field: "message.data" } ] } ])),
                  reply(403, fcm_error(403, "PERMISSION_DENIED", "Permission 'cloudmessaging.messages.create' denied")))

    refused = @fcm.deliver(@phone, push_message(alarm: false))
    denied = @fcm.deliver(@phone, push_message(alarm: false))

    assert_equal [ false, false ], [ refused.gone, refused.again ]
    assert_equal [ "failed", "403 PERMISSION_DENIED Permission 'cloudmessaging.messages.create' denied", false, false ],
                 [ denied.outcome, denied.answer, denied.gone, denied.again ]
  end

  test "a busy or failing Firebase, no connection, or no sign-in is tried again" do
    @replies.push(reply(429, fcm_error(429, "RESOURCE_EXHAUSTED", "Quota exceeded")), reply(503, "Service Unavailable"),
                  Errno::ECONNRESET.new)

    results = 3.times.map { @fcm.deliver(@phone, push_message(alarm: false)) }
    no_sign_in = Push::Fcm.new(project: "hicoach-test", http: method(:answer),
                               credentials: NoSignIn.new)
                          .deliver(@phone, push_message(alarm: false))

    assert_equal [ [ "failed", false, true ] ] * 3, results.map { [ _1.outcome, _1.gone, _1.again ] }
    assert_equal "429 RESOURCE_EXHAUSTED Quota exceeded", results.first.answer
    assert_equal [ "failed", "Couldn't sign in to Firebase (Signet::AuthorizationError)", true ],
                 [ no_sign_in.outcome, no_sign_in.answer, no_sign_in.again ]
  end

  test "through the job: a busy Firebase is tried again, a phone it no longer knows is removed, and the token is in no answer or log line" do
    travel_to t("2026-12-12 08:45")
    notification = Notify.record(user: users(:daniel), kind: "booking_requested", lesson: lessons(:priya_request))
    clear_enqueued_jobs
    echo = fcm_error(404, "NOT_FOUND", "Requested entity #{@phone.token} was not found.", [ { errorCode: "UNREGISTERED" } ])
    @replies.push(reply(503, fcm_error(503, "UNAVAILABLE", "The service is currently unavailable for #{@phone.token}.")), reply(404, echo))
    log = StringIO.new
    was_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)

    with_push do
      Push.current = @fcm
      assert_enqueued_with(job: PushJob) { PushJob.perform_now(notification.id, @phone.id) }
      perform_enqueued_jobs(only: PushJob)
    end

    rows = PushMessage.where(notification: notification).order(:created_at).to_a
    assert_equal [ "503 UNAVAILABLE The service is currently unavailable for [token].", "404 UNREGISTERED Requested entity [token] was not found." ],
                 rows.map(&:answer)
    assert_equal [ nil, nil ], rows.map(&:push_device_id)
    assert_not PushDevice.exists?(@phone.id)
    assert_not_includes log.string, @phone.token
  ensure
    Rails.logger = was_logger
  end
end
