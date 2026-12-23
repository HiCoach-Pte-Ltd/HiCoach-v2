require "test_helper"

# The student pages' four tabs, Home, Lessons, Messages and Account, as the student side of the app has
# them (Joshua, 12 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa's daughter Chloe has a lesson with Daniel
# at 11 today and every Saturday after.
class WebTabPagesTest < ActionDispatch::IntegrationTest
  TABS = { "/home" => "/home", "/lessons" => "/lessons", "/home/history" => "/lessons", "/messages" => "/messages",
           "/account" => "/account", "/account/children" => "/account", "/account/holidays" => "/account",
           "/chat/daniel-reyes" => "/messages" }.freeze

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  def newcomer
    @newcomer ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239876")
  end

  def sign_in(user)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  def message_from_daniel(text, at)
    conversation = Conversation.find_or_create_by!(coach_profile: coach, person: lisa)
    Chat::Post.new(conversation, sender: users(:daniel), as: "coach", text: text, now: t(at)).call
  end

  def assert_marked(tab_path)
    assert_select "nav.web-tabs[aria-label=Main] a.web-tab", 4
    assert_select "nav.web-tabs a[aria-current]", 1
    assert_select "nav.web-tabs a[aria-current][href=?]", tab_path
  end

  test "every signed-in page has the four tabs, with its own tab marked" do
    at_sample_time do
      sign_in(lisa)
      TABS.each do |path, tab|
        get path
        assert_response :ok, path
        assert_marked(tab)
        assert_select "a.web-skip[href='#main']"
        assert_select "main#main"
      end
      # On a tab's own address the mark says it is this page; on a page under it, only which tab it is in.
      get "/lessons"
      assert_select "a.web-tab[href='/lessons'][aria-current=page]"
      get "/home/lessons/#{lessons(:chloe_dec_19).id}"
      assert_select "a.web-tab[href='/lessons'][aria-current=true]"
      assert_select "a.web-head-back[href='/lessons']", "Lessons"
    end
  end

  test "signed out, the pages have the logo bar and no tabs" do
    %w[/home /lessons /messages /account].each do |path|
      get path
      assert_response :ok, path
      assert_select "nav.web-tabs", 0
      assert_select ".web-logo"
    end
  end

  test "Home for Lisa: the band, her next lesson, what comes up and her coach" do
    at_sample_time do
      sign_in(lisa)
      get "/home"
    end
    assert_select ".web-band-title", "Hi Lisa"
    assert_select ".web-band-soft", "Sat 12 Dec"
    assert_select ".web-band-next a.web-agenda-next[href=?]", "/home/lessons/#{lessons(:chloe_today).id}"
    assert_select ".web-band-next .web-agenda-day", "Today"
    assert_select ".web-section-label", "Coming up"
    assert_select "a.web-agenda[href=?] .web-agenda-day", "/home/lessons/#{lessons(:chloe_dec_19).id}", "Sat 19 Dec"
    assert_select ".web-coach-card" do
      assert_select ".web-coach-name", "Daniel Reyes"
      assert_select "a.web-button[href=?]", "/#{coach.slug}", "Book"
      assert_select "a.web-button-secondary[href=?]", "/chat/#{coach.slug}", "Message"
    end
    assert_select ".web-empty", 0
  end

  test "Home and Lessons word a lesson's card the same way, as the app does" do
    card = ->(path) { css_select("a.web-agenda[href='#{path}']").first.text.squish }
    lesson = "/home/lessons/#{lessons(:chloe_dec_19).id}"
    at_sample_time do
      sign_in(lisa)
      get "/home"
      on_home = card.(lesson)
      assert_equal "Sat 19 Dec 11:00 am 1 h Tennis with Daniel Chloe Condo court, East Coast", on_home
      get "/lessons"
      assert_equal on_home, card.(lesson)
    end
  end

  test "Home for someone new: the band and what to do first" do
    sign_in(newcomer)
    get "/home"
    assert_select ".web-band-title", "Hi Tom"
    assert_select ".web-empty-title", Student::Home::NEW_TITLE
    assert_select ".web-empty-text", Student::Home::FIND_LINE
    assert_select ".web-empty a.web-button[href='/explore']", "Find a coach"
    assert_select ".web-agenda", 0
    assert_select ".web-coach-card", 0
  end

  test "Home for a coach with no lessons as a student says where their coaching is" do
    sign_in(coach.user)
    get "/home"
    assert_select ".web-empty-title", "You coach on HiCoach"
    assert_select ".web-empty-text", "Your lessons, students and wallet are in the HiCoach app, and at coach.hicoach.app in a browser."
    assert_select ".web-empty a[href='https://coach.hicoach.app/#/home']", "Go to the coach app"
    assert_select ".web-empty a[href='/explore']", "Find a coach"
  end

  test "Home for someone whose coach's account is switched off asks for a coach's link, as it can be switched on again" do
    CoachStudent.create!(coach_profile: coach, learner: Learner.create!(user: newcomer, name: "Tom"), payer: newcomer, joined_on: Date.new(2026, 12, 1))
    coach.user.update!(switched_off_at: t("2026-12-10 09:00"))
    sign_in(newcomer)
    get "/home"
    assert_select ".web-empty-text", Student::Home::NEW_LINE
    assert_select ".web-empty a", 0
  end

  test "someone whose only coach was removed reads that the coach is gone, with Find a coach on every empty tab" do
    CoachStudent.create!(coach_profile: coach, learner: Learner.create!(user: newcomer, name: "Tom"), payer: newcomer, joined_on: Date.new(2026, 12, 1))
    coach.user.update!(switched_off_at: t("2026-12-10 09:00"))
    coach.update!(removed_at: t("2026-12-10 09:00"))
    sign_in(newcomer)
    { "/home" => "Daniel is no longer on HiCoach", "/lessons" => Student::App::ComingUp::NONE_TITLE,
      "/messages" => Student::App::ChatList::NONE_TITLE }.each do |path, title|
      get path
      assert_select ".web-empty-title", title
      assert_select ".web-empty-text", Student::Home::GONE_LINE
      assert_select ".web-empty a.web-button[href='/explore']", "Find a coach"
    end
  end

  test "Lessons: coming up, and the history of past ones" do
    at_sample_time do
      sign_in(lisa)
      get "/lessons"
      assert_select ".web-switch a[aria-current=page]", "Coming up"
      assert_select "a.web-agenda-next[href=?]", "/home/lessons/#{lessons(:chloe_today).id}"
      assert_select "a.web-agenda[href=?]", "/home/lessons/#{lessons(:chloe_dec_19).id}"
    end

    travel_to(t("2026-12-12 12:30")) do
      get "/home/history"
      assert_select ".web-switch a[aria-current=page]", "History"
      assert_select "a.web-past[href=?]", "/home/lessons/#{lessons(:chloe_today).id}"
    end
  end

  test "Lessons with nothing booked says so, and how to book" do
    sign_in(newcomer)
    get "/lessons"
    assert_select ".web-empty-title", Student::App::ComingUp::NONE_TITLE
    assert_select ".web-empty-text", Student::Home::FIND_LINE
    assert_select ".web-empty a.web-button[href='/explore']", "Find a coach"
    get "/home/history"
    assert_select ".web-empty"
  end

  test "Messages lists the chat with its last line and the unread number, also on the tab" do
    message_from_daniel("See you at 11. Bring water.", "2026-12-12 08:20")
    at_sample_time do
      sign_in(lisa)
      get "/messages"
    end
    assert_select "a.web-chat-row[href=?]", "/chat/#{coach.slug}" do
      assert_select ".web-chat-row-name", "Daniel Reyes"
      assert_select ".web-chat-row-preview", "See you at 11. Bring water."
      assert_select ".web-unread", "1"
    end
    assert_select "a.web-tab[href='/messages'] .web-tab-badge", "1"
    assert_select "a.web-tab[href='/messages'] .web-sr", ", 1 unread"
  end

  test "Messages with no chat says there are none yet, and how one starts" do
    sign_in(newcomer)
    get "/messages"
    assert_select ".web-empty-title", Student::App::ChatList::NONE_TITLE
    assert_select ".web-empty-text", Student::Home::FIND_LINE
    assert_select ".web-empty a.web-button[href='/explore']", "Find a coach"
    assert_select ".web-tab-badge", 0
  end

  test "Lessons and Messages with nothing in them, for someone who has a coach, say how to start" do
    CoachStudent.create!(coach_profile: coach, learner: Learner.create!(user: newcomer, name: "Tom"), payer: newcomer, joined_on: Date.new(2026, 12, 1))
    sign_in(newcomer)
    { "/lessons" => Student::App::ComingUp::NONE_LINE, "/messages" => Student::App::ChatList::NONE_LINE }.each do |path, line|
      get path
      assert_select ".web-empty-text", line
      assert_select ".web-empty a", 0
    end
  end

  test "Account has the rows and sign out; Google Calendar only while it is on" do
    at_sample_time do
      sign_in(lisa)
      get "/account"
      assert_select ".web-page-sub", lisa.name
      assert_select "a.web-row-link[href='/account/children'] .web-row-name", "Your children"
      assert_select "a.web-row-link[href='/account/children'] .web-row-value", "Chloe"
      assert_select "a.web-row-link[href='/account/holidays'] .web-row-name", "Holidays"
      assert_select "a.web-row-link[href='/explore'] .web-row-name", "Find a coach"
      assert_select "a.web-row-link[href='/account/whatsapp'] .web-row-name", "WhatsApp"
      assert_select "a.web-row-link[href='/account/calendar']", 0
      assert_select "form.web-account-signout button", "Sign out"

      # "Your card" opens the card page, where a card is added or replaced, while payments are on.
      assert_select "a.web-row-link[href='/account/card']", 0
      with_payments do
        get "/account"
        assert_select "a.web-row-link[href='/account/card'] .web-row-name", "Your card"
      end

      with_google_calendar do
        get "/account"
        assert_select "a.web-row-link[href='/account/calendar'] .web-row-name", "Google Calendar"
      end
    end
  end

  test "the old addresses still answer, and messages can't be a coach's address" do
    at_sample_time do
      sign_in(lisa)
      %w[/home /home/history /account/children /account/holidays /account/calendar].each do |path|
        get path
        assert_response :ok, path
      end
      get "/home/lessons/#{lessons(:chloe_today).id}"
      assert_response :ok
    end
    assert_includes Coach::BookingPage::RESERVED, "messages"
  end
end
