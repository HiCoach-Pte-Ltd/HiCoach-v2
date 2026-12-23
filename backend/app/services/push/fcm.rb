require "googleauth"
require "net/http"

module Push
  # Firebase Cloud Messaging's HTTP v1 API, read 13 Dec 2026:
  # https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages/send and
  # https://firebase.google.com/docs/reference/fcm/rest/v1/ErrorCode
  #
  # One message a phone, sent to its registration token. The server signs in as its own service
  # account (Application Default Credentials: on Cloud Run, the account it runs as), which needs the role
  # "Firebase Cloud Messaging API Admin" in the Firebase project; no key file exists.
  #
  # An alarm carries the iPhone's time-sensitive interruption level. On Android it goes as a data-only,
  # high-priority message, with no notification block: the phone shows nothing itself, and the app's
  # background handler shows it as a full-screen notice over the lock screen
  # (mobile/lib/core/push/firebase_push_phone.dart), from the title and body in data. It lives an hour
  # (ALARM_FOR): a phone that was off longer doesn't ring for a stale request, and the next reminder
  # carries the alarm anyway. No v2 app is live yet, so every v2 build that gets this has the handler;
  # no older form is sent by app version. Every other push is an ordinary notification, and on Android
  # names its notice channel (Push::Words), which the app makes at start with the phone's notification
  # sound.
  #
  # Every push says until when it is kept for a phone that is off (expires_at, an alarm's an hour at most):
  # android.ttl, and the iPhone's apns-expiration.
  #
  # data is what the app reads (mobile/lib/core/push/push_phone.dart, PushNotice): the kind, the
  # address it opens, the alarm, the channel, and the login it is for, so a notice still on a phone
  # that another login has signed in on since opens only Home. A chat message's push also carries the
  # conversation's id, and a notice's the notice's.
  class Fcm
    SCOPE = "https://www.googleapis.com/auth/firebase.messaging".freeze
    # How long an alarm is kept for a phone that is off, at most.
    ALARM_FOR = 1.hour
    # The longest Firebase keeps any message; it refuses a longer ttl.
    KEPT_FOR = 28.days

    # The server couldn't sign in to Firebase.
    class Unreachable < StandardError; end

    # http: what sends a request and returns the response; credentials: what signs it (tests pass
    # their own of each).
    def initialize(project:, http: nil, credentials: nil)
      @project = project
      @http = http || method(:send_request)
      @credentials = credentials
    end

    def deliver(device, message)
      request = Net::HTTP::Post.new(URI("https://fcm.googleapis.com/v1/projects/#{@project}/messages:send"))
      request["Authorization"] = authorization
      request["Content-Type"] = "application/json"
      request.body = { message: payload(device, message) }.to_json
      read(@http.call(request), device.token)
    rescue Unreachable => e
      Result.failed(e.message, again: true)
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      Result.failed("Firebase couldn't be reached (#{e.class})", again: true)
    end

    private

    def payload(device, message)
      now = Time.current
      kept_until = [ message.expires_at, now + (message.alarm ? ALARM_FOR : KEPT_FOR) ].min
      # A protobuf Duration, in whole seconds.
      ttl = "#{(kept_until - now).ceil}s"
      aps = { sound: "default" }
      aps["interruption-level"] = "time-sensitive" if message.alarm
      data = { kind: message.kind, address: message.address, alarm: message.alarm.to_s, channel: message.channel,
               user: device.user_id, notice: message.notice }.compact
      if message.alarm && device.platform == "android"
        return { token: device.token, data: data.merge(title: message.title, body: message.body), android: { priority: "high", ttl: ttl } }
      end

      # The app's own name for it (androidChannelId in push_phone.dart), so a plain "requests" of the old app's can't silence it.
      android = { channel_id: "hicoach_#{message.channel}" }
      apns = { headers: { "apns-expiration" => kept_until.to_i.to_s }, payload: { aps: aps } }
      # Shown once on the phone: Android replaces the notice with the same tag, the iPhone the one with the
      # same apns-collapse-id (64 bytes at most). For a chat that is its newest message, and the iPhone groups
      # by thread-id; for a notice, a push sent again because Firebase's first answer never came.
      once = message.chat ? "chat-#{message.chat}" : (message.notice && "notice-#{message.notice}")
      if once
        android[:tag] = once
        apns[:headers]["apns-collapse-id"] = once
      end
      if message.chat
        data[:conversation] = message.chat
        aps["thread-id"] = once
      end
      { token: device.token, notification: { title: message.title, body: message.body }, data: data,
        android: { ttl: ttl, notification: android }, apns: apns }
    end

    # 200 is sent. A phone Firebase no longer knows (UNREGISTERED, or a token it calls invalid) is
    # gone. Busy or failing (429, 5xx) is tried again. Anything else failed, and isn't tried again.
    # Firebase's answer is kept without the token.
    def read(response, token)
      status = response.code.to_i
      json = begin
        JSON.parse(response.body.to_s)
      rescue JSON::ParserError
        {}
      end
      json = {} unless json.is_a?(Hash)
      return Result.sent(json["name"]) if status.between?(200, 299)

      error = json["error"].is_a?(Hash) ? json["error"] : {}
      code = error_code(error) || error["status"]
      answer = [ status, code, error["message"].presence ].compact.join(" ").gsub(token, "[token]")
      Result.failed(answer, gone: gone?(status, code, error), again: status == 429 || status >= 500)
    end

    def details(error) = Array(error["details"]).select { _1.is_a?(Hash) }

    def error_code(error) = details(error).filter_map { _1["errorCode"] }.first

    def gone?(status, code, error)
      # A bare 404 (a wrong project, the API switched off) says nothing about the phone: it stays.
      return true if code == "UNREGISTERED"
      return false unless status == 400

      details(error).any? { |detail| Array(detail["fieldViolations"]).any? { _1.is_a?(Hash) && _1["field"] == "message.token" } } ||
        error["message"].to_s.match?(/registration token/i)
    end

    def authorization
      credentials.apply({}).fetch(:authorization)
    rescue StandardError => e
      raise Unreachable, "Couldn't sign in to Firebase (#{e.class})"
    end

    def credentials
      @credentials ||= Google::Auth.get_application_default([ SCOPE ])
    end

    def send_request(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { _1.request(request) }
    end
  end
end
