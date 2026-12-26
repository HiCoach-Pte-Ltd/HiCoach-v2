require "test_helper"

# "Add another parent" in a browser (spec, "Parents and children", 9 Dec 2026). Sat 12 Dec 2026,
# 8:45 am: Lisa pays for her daughter Chloe's lessons with Daniel, and sends her husband Tom a link
# to join as Chloe's parent.
class WebParentLinkPagesTest < ActionDispatch::IntegrationTest
  CHILDREN = "/account/children".freeze

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse",
                          whatsapp_number: "+6591239999")
  end

  def sign_in(user, return_to)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  def sign_out = delete("/auth", params: { return_to: CHILDREN })

  # Lisa makes the link on "Your children"; returns its page's address.
  def lisa_makes_the_link
    sign_in(lisa, CHILDREN)
    post "#{CHILDREN}/#{chloe.id}/parent_link"
    assert_redirected_to "#{CHILDREN}#row-#{chloe.id}"
    "/parent/#{ParentInvite.sole.display_code}"
  end

  test "Lisa makes a link on Your children, and the page shows it to send" do
    at_sample_time do
      sign_in(lisa, CHILDREN)
      get CHILDREN
      assert_includes response.body, "Add another parent"
      assert_includes response.body, "Makes a link to send to the other parent."

      page = lisa_makes_the_link
      follow_redirect!
      assert_select "#row-#{chloe.id} details[open]"
      assert_includes response.body, "Send this link to the other parent. It works once, until Sat 19 Dec."
      assert_includes response.body, ">hicoach.app#{page}</a>"
      assert_includes response.body, %(href="https://wa.me/?text=Join%20me%20as%20Chloe%27s%20parent%20on%20HiCoach)
      assert_not_includes response.body, "Makes a link to send to the other parent."

      # Asking again gives the same link.
      assert_no_difference("ParentInvite.count") { post "#{CHILDREN}/#{chloe.id}/parent_link" }
    end
  end

  test "signed out, the link's page says who asks and offers to sign in" do
    at_sample_time do
      page = lisa_makes_the_link
      sign_out
      get page
      assert_response :ok
      assert_includes response.body, "Join as Chloe&#39;s parent"
      assert_includes response.body, "Lisa Moh asks you to join as a parent of Chloe on HiCoach."
      assert_includes response.body, "Lessons Lisa booked stay on Lisa&#39;s card. You pay for the lessons you book."
      assert_includes response.body, "Sign in to join"
      assert_select ".web-sign-in form[action='/auth/password'] input[name=return_to][value='#{page}']"
      assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

      assert_no_difference("GuardianLink.count") { post "#{page}/join" }
      assert_redirected_to page
    end
  end

  test "Tom signs in and joins; Chloe is on his list, and Lisa can remove him again" do
    at_sample_time do
      page = lisa_makes_the_link
      sign_out
      sign_in(tom, page)
      get page
      assert_includes response.body, %(<button type="submit" class="web-button">Join as Chloe&#39;s parent</button>)

      post "#{page}/join"
      assert_redirected_to CHILDREN
      follow_redirect!
      assert_includes response.body, "You&#39;re now a parent of Chloe."
      assert_includes response.body, %(Chloe <span class="web-child-age">9 this year</span>)
      assert_includes response.body, "Parents: you and Lisa Moh."
      assert_includes response.body, "Remove Chloe"
      assert_not_includes response.body, "Remove Lisa Moh as a parent"

      get page
      assert_includes response.body, "You&#39;re a parent of Chloe"

      # Tom can't remove Lisa.
      post "#{CHILDREN}/#{chloe.id}/parents/#{lisa.id}/remove"
      follow_redirect!
      assert_includes response.body, "You can only remove a parent you added."
      assert GuardianLink.exists?(parent: lisa, learner: chloe)

      sign_out
      sign_in(lisa, CHILDREN)
      get CHILDREN
      assert_includes response.body, "Parents: you and Tom Lee."
      assert_includes response.body, "Remove Tom Lee as a parent"
      assert_not_includes response.body, "Remove Chloe"

      post "#{CHILDREN}/#{chloe.id}/parents/#{tom.id}/remove"
      assert_redirected_to CHILDREN
      follow_redirect!
      assert_includes response.body, "Tom Lee is no longer a parent of Chloe."
      assert_not_includes response.body, "Parents: you and"
    end
    assert_not GuardianLink.exists?(parent: tom, learner: chloe)
  end

  test "removing a shared child or a parent asks first and says what happens" do
    at_sample_time do
      page = lisa_makes_the_link
      sign_out
      sign_in(tom, page)
      post "#{page}/join"
      get CHILDREN
      assert_select "div[popover] h2", "Remove Chloe?"
      assert_select "div[popover] p", "Chloe comes off your list and stays on Lisa Moh's."

      sign_out
      sign_in(lisa, CHILDREN)
      get CHILDREN
    end
    assert_select "div[popover] h2", "Remove Tom Lee as a parent?"
    assert_select "div[popover] p", "Tom Lee can no longer book for Chloe or see the lessons and classes others book for Chloe."
    assert_select "div[popover] p", "Lessons and class places Tom booked stay with Tom, who still sees them and pays for them. Tom is told."
  end

  test "a removed parent who paid for a lesson keeps the child on the list, with the reason and no form to change them" do
    GuardianLink.find_or_create_by!(parent: lisa, learner: chloe)
    lessons(:chloe_jan_2).update_columns(payer_id: tom.id)
    at_sample_time do
      sign_in(tom, CHILDREN)
      get CHILDREN
    end
    assert_select "#row-#{chloe.id} .web-hint", /You're no longer Chloe's parent on HiCoach/
    assert_select "#row-#{chloe.id} form", 0
  end

  test "the link's page has no way back when signed out, and goes back Home when signed in" do
    at_sample_time do
      page = lisa_makes_the_link
      sign_out
      get page
      assert_select ".web-head-back", 0
      sign_in(tom, page)
      get page
    end
    assert_select ".web-head-back[href='/home']", text: /Home/
  end

  test "a used link, an ended link and the sender's own link say why they can't be used" do
    users(:marcus).update!(password: "correct-horse")
    at_sample_time do
      page = lisa_makes_the_link
      get page
      assert_includes response.body, "This link can&#39;t be used"
      assert_includes response.body, "This is your own link. Send it to the other parent: it works once, until Sat 19 Dec."
      assert_select "main a.web-button[href='#{CHILDREN}']", "Your children"
      assert_no_difference("GuardianLink.count") { post "#{page}/join" }
      assert_redirected_to page

      sign_out
      sign_in(tom, page)
      post "#{page}/join"
      sign_out
      sign_in(users(:marcus), page)
      get page
      assert_includes response.body, "This link has already been used. Ask Lisa for a new one."
      assert_select "main a.web-button[href='/home']", "Your lessons"
      assert_no_difference("GuardianLink.count") { post "#{page}/join" }
      assert_redirected_to page
    end

    late = ParentInvite.create!(learner: chloe, invited_by: lisa, expires_at: t("2026-12-12 08:00"))
    at_sample_time { get "/parent/#{late.display_code}" }
    assert_includes response.body, "This link ended on Sat 12 Dec. Ask Lisa for a new one."
    assert_not_includes response.body, "Join as Chloe"
  end

  test "Lisa's own link, used or ended, tells her to make a new one, not to ask Lisa" do
    page = at_sample_time { lisa_makes_the_link }
    ParentInvite.sole.update!(used_at: t("2026-12-12 09:00"), used_by: tom)
    late = ParentInvite.create!(learner: chloe, invited_by: lisa, expires_at: t("2026-12-12 08:00"))
    at_sample_time do
      get page
      assert_select ".web-lines p", "This link has already been used. Make a new one under Your children."
      assert_select "main a.web-button[href='#{CHILDREN}']", "Your children"
      get "/parent/#{late.display_code}"
      assert_select ".web-lines p", "This link ended on Sat 12 Dec. Make a new one under Your children."
    end
  end

  test "a code that matches no link, and someone else's child, are not found" do
    get "/parent/AAAAA-AAAAA"
    assert_response :not_found
    assert_select ".web-head-line", "Check it was copied in full, or ask the other parent to send it again."

    at_sample_time do
      sign_in(lisa, CHILDREN)
      assert_no_difference("ParentInvite.count") { post "#{CHILDREN}/#{learners(:marcus).id}/parent_link" }
      assert_response :not_found
      post "#{CHILDREN}/#{learners(:marcus).id}/parents/#{users(:marcus).id}/remove"
      assert_response :not_found
    end
  end

  test "a parent who paid for a lesson is told that the child stays on the list, before and after they stop being a parent" do
    at_sample_time do
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)
      lessons(:chloe_jan_2).update_columns(payer_id: tom.id, status: "completed", starts_at: t("2026-12-05 11:00"), ends_at: t("2026-12-05 12:00"))
      sign_in(tom, CHILDREN)
      get CHILDREN
      assert_select "div[popover] p", "The lessons and class places you paid for stay on your pages, so Chloe stays on your list."
      assert_select "div[popover] p", { text: /comes off your list/, count: 0 }

      post "#{CHILDREN}/#{chloe.id}/remove"
      follow_redirect!
      assert_select ".web-notice", "You're no longer Chloe's parent on HiCoach."
      assert_select "#row-#{chloe.id}"
    end
    assert_not GuardianLink.exists?(parent: tom, learner: chloe)
  end

  test "removing a parent who waits for a place in a full class says that the place in line goes" do
    says = "Tom's places in line for Chloe are given up. Nothing is charged."
    at_sample_time do
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)
      sign_in(lisa, CHILDREN)
      get CHILDREN
      assert_select "div[popover] p", { text: says, count: 0 }
      CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
                 min_students: 1, title: "Beginners' clinic", rates: (1..2).map { { students: _1, hourly_rate_cents: 5000 } } }
      full = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: Time.current).call
      GroupClassWait.create!(group_class: full, learner: chloe, payer: tom)
      get CHILDREN
      assert_select "div[popover] p", says
    end
  end
end
