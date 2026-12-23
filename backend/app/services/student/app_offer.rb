module Student
  # The phone app, offered at the foot of a coach's booking page and a lesson link page (spec, "Deep
  # links": the student pages offer the app; where on the page is Recommended: Claude's choice, 13 Dec
  # 2026). The App Store and Google Play listings are the live app's, the ones the website links to
  # (website/build.py); v2 ships as an update to them. On a booking page the Google Play link carries
  # the coach (`coach=daniel-reyes`), which the app reads from Google Play after a fresh install and
  # opens that coach's page once the person signs in. iOS has nothing like it, so the page says to tap
  # the link again once the app is installed.
  class AppOffer
    APP_STORE_URL = "https://apps.apple.com/sg/app/hicoach/id6743620828".freeze
    PLAY_URL = "https://play.google.com/store/apps/details?id=com.app.hiCoach".freeze
    TITLE = "The HiCoach app".freeze
    APP_STORE_LABEL = "App Store".freeze
    PLAY_LABEL = "Google Play".freeze

    # A booking page: Google Play remembers the coach. coach_slug: "daniel-reyes".
    def self.booking_page(coach_slug) = new(coach_slug:, again: "On an iPhone, tap the link again once the app is installed, and this page opens in it.")

    # A lesson link page: the lesson isn't remembered through an install on either phone, and on Android a
    # lesson link always opens here, in the browser (AndroidManifest.xml leaves /l/ out), so only an
    # iPhone opens it in the app.
    def self.lesson_link = new(coach_slug: nil, again: "On an iPhone, tap the link again once the app is installed, and this lesson opens in it.")

    # A lesson's own page, and Home after a booking, for someone whose phone can't be told of the coach's answer.
    def self.lesson_page = new(coach_slug: nil, again: nil)

    # nil when there is nothing more to do once the app is installed.
    attr_reader :again_line

    def initialize(coach_slug:, again:)
      @coach_slug = coach_slug
      @again_line = again
    end

    def line = "See your lessons, book and message your coach on your phone."
    def app_store_url = APP_STORE_URL

    # Google Play hands the app the referrer as given: "coach=daniel-reyes".
    def play_url
      return PLAY_URL unless @coach_slug

      "#{PLAY_URL}&#{URI.encode_www_form(referrer: "coach=#{@coach_slug}")}"
    end
  end
end
