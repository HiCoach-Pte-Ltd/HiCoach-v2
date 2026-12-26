# What a server must be told before it starts (docs/deploy/live.md, "Every setting and key"). A setting that is
# missing or can't be right would otherwise show days later, as a calendar that can't be connected, a card that isn't
# charged or a code that never comes. So the web server (config.ru) and the jobs worker (bin/jobs) stop with a
# sentence that names each one, and the version before keeps running. Tasks (bin/rails ...) aren't asked: the night's
# import and the rehearsal run with only what they need.
module ServerSettings
  # On every server.
  EVERYWHERE = %w[DEVISE_JWT_SECRET_KEY ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY
                  ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT].freeze
  # On the live server as well. What can wait (Google Calendar, Apple's key, blocked words, Sentry) isn't here.
  LIVE = %w[ADMIN_HOST LOAD_BALANCER_IPS CORS_ORIGINS GOOGLE_CLIENT_IDS GOOGLE_WEB_CLIENT_ID APPLE_CLIENT_IDS APPLE_WEB_CLIENT_ID
            GOOGLE_MAPS_API_KEY AIRWALLEX_CLIENT_ID AIRWALLEX_API_KEY AIRWALLEX_WEBHOOK_SECRET
            SMTP_ADDRESS SMTP_USERNAME SMTP_PASSWORD MEDIA_BUCKET MEDIA_SIGNER ID_BUCKET FCM_PROJECT].freeze
  # What makes a server the test site or the rehearsal, and not the live one.
  NOT_LIVE = %w[HICOACH_STAGING HICOACH_REHEARSAL_DATABASE].freeze

  def self.check!(env = ENV)
    wrong = wrong(env)
    abort "HiCoach didn't start: #{wrong.join(' ')} (docs/deploy/live.md, \"Every setting and key\")" if wrong.any?
  end

  # A sentence for each thing that is wrong. Never what a setting holds: some are secret.
  def self.wrong(env)
    missing = (EVERYWHERE + (live?(env) ? LIVE : [])).select { env[_1].blank? }
    [ ("Not set: #{missing.join(', ')}." if missing.any?), *(live?(env) ? wrong_on_live(env) : wrong_elsewhere(env)) ].compact
  end

  def self.live?(env) = NOT_LIVE.none? { env[_1].present? }

  def self.wrong_on_live(env)
    [
      ("AIRWALLEX_LIVE isn't 1, so no real card could be charged." if env["AIRWALLEX_LIVE"] != "1"),
      ("SOLID_QUEUE_IN_PUMA is set, so the jobs would run even when they are switched off." if env["SOLID_QUEUE_IN_PUMA"].present?),
      ("ID_BUCKET is the same as MEDIA_BUCKET, which keeps deleted files for some days." if env["ID_BUCKET"].present? && env["ID_BUCKET"].strip == env["MEDIA_BUCKET"].to_s.strip),
      ("WEB_BASE_URL must start with https://." if env["WEB_BASE_URL"].present? && !env["WEB_BASE_URL"].strip.start_with?("https://")),
      ("ADMIN_HOST must be an address alone, such as admin.hicoach.app." if env["ADMIN_HOST"].to_s.match?(%r{[/:\s]})),
      not_among(env, "GOOGLE_WEB_CLIENT_ID", "GOOGLE_CLIENT_IDS"),
      not_among(env, "APPLE_WEB_CLIENT_ID", "APPLE_CLIENT_IDS")
    ]
  end

  def self.wrong_elsewhere(env)
    [ ("AIRWALLEX_LIVE is 1 on a test server, so real cards would be charged." if env["AIRWALLEX_LIVE"] == "1") ]
  end

  # The sign-in button's own id has to be one the server accepts, or everybody is refused after signing in.
  def self.not_among(env, one, all)
    "#{one} isn't one of #{all}." if [ env[one], env[all] ].all?(&:present?) && env[all].split(",").map(&:strip).exclude?(env[one].strip)
  end
  private_class_method :wrong_on_live, :wrong_elsewhere, :not_among
end
