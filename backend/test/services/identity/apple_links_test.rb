require "test_helper"
require Rails.root.join("test/support/apple_stand_in")

# Ending a person's Sign in with Apple when they close their account: kept at sign-in, ended at the closing, tried
# again by the hourly sweep, and nothing at all while it is off. Apple is a stand-in.
module Identity
  class AppleLinksTest < ActionDispatch::IntegrationTest
    include ActiveJob::TestHelper

    IPHONE = "com.app.hiCoach".freeze
    WEB = "app.hicoach.web".freeze

    setup { travel_to t("2026-12-12 08:45") }

    def priya = users(:priya)
    def links = AppleLink.where(user: priya).order(:client_id).map { [ _1.client_id, _1.refresh_token ] }

    def app_sign_in(code: "one", client: IPHONE, **more)
      AppleToken.stub(:verify, { uid: "a-priya", email: priya.email, client_id: client }) do
        perform_enqueued_jobs(only: AppleLinkJob) do
          post "/api/v1/sessions/apple", params: { identity_token: "x", authorization_code: code, **more }.compact, as: :json
        end
      end
      assert_response :created
    end

    def web_sign_in(code: "two")
      AppleToken.stub(:verify, { uid: "a-priya", email: priya.email, client_id: WEB }) do
        perform_enqueued_jobs(only: AppleLinkJob) { post "/auth/apple", params: { id_token: "x", code: code }, as: :json }
      end
      assert_equal({ "ok" => true }, response.parsed_body)
    end

    # Priya with nothing outstanding, so the account can close.
    def close = CloseAccount.new(User.find(priya.id), now: Time.current).close!("CLOSE")

    def clear_up
      Lesson.where(payer: priya).or(Lesson.where(learner: Learner.where(user: priya))).update_all(status: "cancelled")
      CreditBatch.where(payer: priya).update_all(paid_back_minutes: Arel.sql("minutes")) if CreditBatch.where(payer: priya).any?
      assert CloseAccount.new(User.find(priya.id)).clear?, CloseAccount.new(User.find(priya.id)).call[:outstanding].inspect
    end

    test "each sign-in with Apple keeps its newest token, one for the iPhone app and one for the web, stored scrambled" do
      AppleStandIn.with do |apple|
        app_sign_in
        web_sign_in
        app_sign_in(code: "three", redirect_uri: "https://api.hicoach.app/api/v1/sessions/apple/callback")
        assert_equal [ [ WEB, "token-for-two" ], [ IPHONE, "token-for-three" ] ], links
        assert_equal [ [ IPHONE, "one", nil ], [ WEB, "two", WebAddress.url("auth/apple") ],
                       [ IPHONE, "three", "https://api.hicoach.app/api/v1/sessions/apple/callback" ] ], apple.traded
      end
      stored = ActiveRecord::Base.connection.select_values("SELECT refresh_token FROM apple_links").join
      assert_no_match(/token-for/, stored)
    end

    test "Apple being down never stops a sign-in, and an app that sends no code signs in as before" do
      AppleStandIn.with do |apple|
        app_sign_in(code: nil)
        assert_empty apple.traded
        apple.down = true
        app_sign_in
        assert_empty links
      end
    end

    test "closing the account ends each sign-in at Apple and forgets its token" do
      AppleStandIn.with do |apple|
        app_sign_in
        web_sign_in
        clear_up
        close
        assert_equal [ [ IPHONE, "token-for-one" ], [ WEB, "token-for-two" ] ], apple.ended.sort_by(&:last)
        assert_empty links
        assert_empty CloseAccount.left_outside.where(id: priya)
      end
    end

    test "when Apple is down the account closes all the same, and the hourly sweep ends the sign-in later" do
      AppleStandIn.with do |apple|
        app_sign_in
        clear_up
        apple.down = true
        assert_error_reported(AppleLinks::Unavailable) { assert_equal CloseAccount::NOTICE, close[:notice] }
        assert priya.reload.closed_at
        assert_equal [ [ IPHONE, "token-for-one" ] ], links

        CloseAccount.sweep(now: 1.hour.from_now)
        assert_equal 1, links.size
        apple.down = false
        CloseAccount.sweep(now: 2.hours.from_now)
        assert_equal [ [ IPHONE, "token-for-one" ] ], apple.ended
        assert_empty links
      end
    end

    test "while it is off nothing is kept or asked, and an account closes as before" do
      assert_not AppleLinks.on?, "the tests' machine has no key"
      app_sign_in
      web_sign_in
      assert_empty AppleLink.all
      AppleLink.create!(user: priya, client_id: IPHONE, refresh_token: "from when it was on")
      clear_up
      assert_no_error_reported { close }
      assert priya.reload.closed_at
      assert_empty CloseAccount.left_outside.where(id: priya), "nothing for the sweep to try"
    end
  end
end
