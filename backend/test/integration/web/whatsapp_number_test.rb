require "test_helper"

# Signing up on a student page: the WhatsApp number is asked for once, before the page itself.
class WebWhatsappNumberTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
    )
    @link = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
    users(:lisa).update!(whatsapp_number: nil)
  end

  def path = "/l/#{@link.display_code}"
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  def sign_in_on_the_page
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
  end

  test "signed out, the page shows the lesson as before" do
    at_sample_time { get path }
    assert_response :ok
    assert_includes response.body, "Sign in to accept"
    refute_includes response.body, "Your WhatsApp number"
  end

  test "after signing in, the number is asked for before the lesson can be confirmed" do
    at_sample_time do
      sign_in_on_the_page
      get path
      assert_response :ok
      assert_includes response.body, "Your WhatsApp number"
      refute_includes response.body, ">Accept</button>"

      # Confirming without it goes nowhere.
      post "#{path}/confirm"
      assert_redirected_to path
      assert_equal "waiting_for_student", @link.lesson.reload.status

      post "/account/whatsapp_number", params: { whatsapp_number: "9123 4567", return_to: path }
      assert_redirected_to path
      get path
      assert_includes response.body, ">Accept</button>"
    end
    assert_equal "+6591234567", users(:lisa).reload.whatsapp_number
  end

  test "a number that doesn't look like one is asked for again, with what was typed" do
    at_sample_time do
      sign_in_on_the_page
      post "/account/whatsapp_number", params: { whatsapp_number: "12345", return_to: path }
      assert_redirected_to path
      get path
    end
    assert_includes response.body, "Type your WhatsApp number"
    assert_includes response.body, 'value="12345"'
    assert_select "#whatsapp-number[aria-invalid=true][aria-describedby~=whatsapp-number-error]"
    assert_select "#whatsapp-number-error", /Type your WhatsApp number/
    assert_nil users(:lisa).reload.whatsapp_number
  end

  test "a coach who signs in here reads that students see the number too, a student that coaches do" do
    { daniel: "Only people you have a lesson, a lesson link", lisa: "Only coaches you have a lesson" }.each do |person, who|
      users(person).update!(whatsapp_number: nil)
      open_session do |browser|
        browser.post "/auth/password", params: { email: users(person).email, password: "correct-horse", return_to: "/home" }
        browser.get "/home"
        browser.assert_select "#whatsapp-number-who", /\A#{who} or a chat with, and HiCoach, can see it\.\z/
      end
    end
  end

  test "the page that asks for the number has a way to sign out" do
    at_sample_time do
      sign_in_on_the_page
      get path
      assert_select "form[action='/auth'] button", "Sign out"
      delete "/auth", params: { return_to: "/home" }
      get path
    end
    assert_includes response.body, "Sign in to accept"
  end

  test "the number can't be set signed out, and only this site's pages are returned to" do
    post "/account/whatsapp_number", params: { whatsapp_number: "91234567", return_to: "https://elsewhere.example/" }
    assert_redirected_to "/home"
    assert_nil users(:lisa).reload.whatsapp_number
  end

  test "Account's WhatsApp row opens the number to change, and says it is saved" do
    users(:lisa).update!(whatsapp_number: "+6591234567")
    sign_in_on_the_page
    get "/account/whatsapp"
    assert_select "h1", "Your WhatsApp number"
    assert_select "a.web-head-back[href='/account']", "Account"
    assert_select "#whatsapp-number[value='+65 9123 4567']"
    assert_select "main form[action='/auth']", 0

    # A number that doesn't look like one: asked again with what was typed, and the old one stays.
    post "/account/whatsapp", params: { whatsapp_number: "9876" }
    assert_redirected_to "/account/whatsapp"
    follow_redirect!
    assert_select "#whatsapp-number[value='9876'][aria-invalid=true]"
    assert_equal "+6591234567", users(:lisa).reload.whatsapp_number

    post "/account/whatsapp", params: { whatsapp_number: "9876 5432" }
    assert_redirected_to "/account"
    follow_redirect!
    assert_select ".web-notice", "WhatsApp number saved."
    assert_select "a[href='/account/whatsapp'] .web-row-value", "+65 9876 5432"
    assert_equal "+6598765432", users(:lisa).reload.whatsapp_number
    assert_equal({ "to_coach" => false }, Notification.find_by!(user: users(:lisa), kind: "whatsapp_number_changed").data)
  end

  test "someone without a number who opens the change page is asked for it as on every page" do
    sign_in_on_the_page
    get "/account/whatsapp"
    assert_select "form[action='/account/whatsapp_number'] button", "Continue"
    assert_select "main form[action='/auth'] button", "Sign out"
  end

  test "signed out, the change page goes to Account and changes nothing" do
    get "/account/whatsapp"
    assert_redirected_to "/account"
    post "/account/whatsapp", params: { whatsapp_number: "9876 5432" }
    assert_redirected_to "/account"
    assert_nil users(:lisa).reload.whatsapp_number
  end
end
