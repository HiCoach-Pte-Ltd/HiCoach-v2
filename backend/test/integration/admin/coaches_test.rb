require "test_helper"
require_relative "admin_test_helper"

# Coaches in the admin panel (spec, Decided by Joshua 9 Dec 2026): the badge (an ID and a certificate, or the ID alone) with a note,
# penalty points staff add and remove, removing a photo or video, and moving a coach's listing.
class AdminCoachesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NOW = "2026-12-12 12:00"

  def coach = coach_profiles(:daniel)
  def at_sample_time(&) = travel_to(t(NOW), &)

  setup { @sam = sign_in_staff }

  test "a coach's page shows what they have earned and what they can withdraw" do
    CoachEarning.where(coach_profile: coach).delete_all
    coach.withdrawals.delete_all
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-01 10:00"), ends_at: t("2026-12-01 11:00"), status: "completed")
    CoachEarning.create!(coach_profile: coach, lesson: lesson, amount_cents: 7612, source: "lesson_charge", earned_at: t("2026-12-01 11:05"))
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    section = CGI.unescapeHTML(response.body[/<section class="admin-card" id="earnings">.*?<\/section>/m].to_s.gsub(/<[^>]+>/, " "))
    assert_match(/Available to withdraw\s*S\$76\.12/, section)
    assert_includes section, "Lesson with Chloe"
    assert_includes section, "S$76.12"
  end

  test "a coach's page shows how they sign in, and each withdrawal as the coach reads it" do
    coach.withdrawals.delete_all
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_includes response.body, "Signs in with password"
    assert_includes response.body, "The coach hasn't asked for a withdrawal yet."

    coach.withdrawals.create!(amount_cents: 45_000, requested_at: t("2026-12-10 09:00"), paid_on: Date.new(2026, 12, 13))
    coach.withdrawals.create!(amount_cents: 12_000, requested_at: t("2026-12-03 09:00"), paid_on: Date.new(2026, 12, 6), status: "paid")
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_equal [ [ "Thu 10 Dec 2026, 9:00 am", "S$450", "To be paid on Sun 13 Dec" ], [ "Thu 3 Dec 2026, 9:00 am", "S$120", "Paid on Sun 6 Dec" ] ],
                 css_select("[aria-label=Withdrawals] tbody tr").map { |row| row.css("td").map { _1.text.strip } }
  end

  test "a coach who took themselves out of Find a coach says so on their page" do
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_select ".admin-pill", text: "Not in Find a coach", count: 0
    coach.update!(in_find_a_coach: false)
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_select ".admin-pill", text: "Not in Find a coach", count: 1
  end

  test "a coach's page shows what they wrote about themselves, and no card while it is empty" do
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_select "#about", 0

    coach.update!(bio: "Junior squads.\n<b>Clay</b> courts.")
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_equal coach.bio, css_select("#about .admin-text").sole.text
  end

  test "a coach with no earnings says so" do
    CoachEarning.where(coach_profile: coach).delete_all
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_includes response.body, "Nothing earned yet."
  end

  test "the lists put their tables in a region that scrolls from the keyboard on a narrow screen" do
    %w[coaches students response_times sports staff lessons?q=Daniel].each do |page|
      get "/admin/#{page}"
      assert_response :ok
      assert_match(/<div class="admin-table-scroll" role="region" tabindex="0" aria-label="[^"]+">\s*<table/, response.body, page)
    end
  end

  test "the coach list and a coach's page" do
    get "/admin/coaches"
    assert_response :ok
    assert_includes response.body, "/admin/coaches/#{coach.id}"

    get "/admin/coaches", params: { q: "daniel" }
    assert_includes response.body, "/admin/coaches/#{coach.id}"
    assert_not_includes response.body, "/admin/coaches/#{coach_profiles(:mei).id}"

    # The one who joined last stands first, and a search looks through the list that is open.
    coach.update!(created_at: 1.minute.from_now, verified_at: nil)
    coach_profiles(:mei).update!(created_at: 2.minutes.from_now, verified_at: Time.current)
    get "/admin/coaches"
    assert_equal [ coach_profiles(:mei), coach ].map { "/admin/coaches/#{_1.id}" }, css_select("tbody a.admin-row-link").first(2).map { _1["href"] }
    get "/admin/coaches", params: { view: "verified", q: "daniel" }
    assert_select ".admin-empty", "No coach matches “daniel”."

    # A WhatsApp number finds the coach too, here and on Lessons and All chats.
    number = coach.user.whatsapp_number.delete_prefix("+65").insert(4, " ")
    get "/admin/coaches", params: { q: number }
    assert_select "tbody tr", 1
    assert_select "a[href=?]", "/admin/coaches/#{coach.id}"

    get "/admin/coaches/#{coach.id}"
    assert_response :ok
    assert_select "a[href=?]", admin_lessons_path(person: coach.user.id), "Their lessons"
    assert_select "a[href=?]", admin_chats_path(view: "all", person: coach.user.id), "Their chats"
    assert_includes response.body, "Daniel Reyes"
    assert_includes response.body, "Penalty points: 0 now"
  end

  test "the list and a coach's page say how many lessons the coach has taught, the old app's too, as the coach's own Earnings does" do
    new_coach = coach_profiles(:new_coach)
    at_sample_time { get "/admin/coaches/#{new_coach.id}" }
    assert_select "#taught", "No lessons taught yet."

    lesson = ->(from, to, status, **more) { create_confirmed(learner: :chloe, payer: users(:lisa), coach_profile: new_coach, starts_at: t(from), ends_at: t(to), status:, **more) }
    lesson.call("2026-11-01 10:00", "2026-11-01 11:00", "completed", paid_in_old_app: true)
    lesson.call("2026-12-05 10:00", "2026-12-05 11:30", "completed")
    lesson.call("2026-12-06 10:00", "2026-12-06 11:00", "cancelled")
    lesson.call("2026-12-13 10:00", "2026-12-13 11:00", "confirmed")

    at_sample_time { get "/admin/coaches" }
    assert_equal "2", css_select("tbody tr").find { _1.at_css("a")["href"].end_with?(new_coach.id) }.css("td")[2].text
    at_sample_time { get "/admin/coaches/#{new_coach.id}" }
    assert_equal "2 lessons taught, 2.5 hours. The last one: Sat 5 Dec 2026.", css_select("#taught").text.squish
  end

  test "past the newest 100 coaches, the list says so" do
    count = Admin::CoachesController::LIST_SIZE + 1 - CoachProfile.count
    count.times { |i| CoachProfile.create!(user: User.create!(name: "Coach #{i}", email: "coach#{i}@example.sg", google_uid: "g#{i}", roles: %w[coach])) }
    get "/admin/coaches"
    assert_select "tbody tr", Admin::CoachesController::LIST_SIZE
    assert_select ".admin-hint", "The newest 100 of 101 are shown. Search to find someone else."
    get "/admin/coaches", params: { q: "daniel" }
    assert_select ".admin-hint", text: /are shown/, count: 0
  end

  def check(**ticked) = post("/admin/coaches/#{coach.id}/verification", params: ticked)
  def badge = Coach::Badge.for(coach.reload)&.label

  test "an ID and a coaching certificate make a coach verified: who, when and what is recorded; taking it away needs a reason" do
    at_sample_time { check(id: "1", certificate: "1", note: "Saw passport and STA certificate") }
    assert_redirected_to "/admin/coaches/#{coach.id}#badge"
    assert_equal "Daniel Reyes is verified.", flash[:notice]
    assert_equal [ t(NOW), t(NOW), "Verified Coach" ], [ coach.reload.verified_at, coach.id_checked_at, badge ]
    given = coach.verifications.sole
    assert_equal [ "given", @sam, "Saw passport and STA certificate" ], [ given.action, given.staff, given.note ]
    check(id: "1", certificate: "1", note: "Again")
    assert_equal "Daniel Reyes is already verified.", flash[:alert]

    delete "/admin/coaches/#{coach.id}/verification", params: { note: " " }
    assert_equal "Write why the badge is taken away.", flash[:alert]
    assert coach.reload.verified?

    travel_to(t("2026-12-13 09:00")) { delete "/admin/coaches/#{coach.id}/verification", params: { note: "Certificate was not genuine" } }
    assert_equal "Daniel Reyes's badge is taken away.", flash[:notice]
    assert_equal [ nil, false, false ], [ badge, coach.verified?, coach.id_checked? ]
    assert_equal %w[given taken_away], coach.verifications.order(:created_at).pluck(:action)

    get "/admin/coaches/#{coach.id}"
    assert_includes response.body, "Certificate was not genuine"
  end

  test "an ID alone reads \"ID checked\" and opens nothing; the certificate later makes the coach verified" do
    at_sample_time { check(id: "1", note: "Saw passport") }
    assert_equal "Daniel Reyes's ID is checked.", flash[:notice]
    assert_equal [ "ID checked", false ], [ badge, coach.verified? ]
    get "/admin/coaches/#{coach.id}"
    assert_select "#badge input[name=id]", 0
    assert_select "#badge input[name=certificate]", 1
    get "/admin/coaches"
    assert_select "tr", text: /Daniel Reyes.*ID checked/m
    get "/admin/coaches", params: { view: "verified" }
    assert_not_includes response.body, "/admin/coaches/#{coach.id}"

    check(id: "1", note: "Saw passport again")
    assert_equal "Tick \"Coaching certificate\" too. Daniel Reyes's ID is already checked.", flash[:alert]
    travel_to(t("2026-12-14 09:00")) { check(certificate: "1", note: "Saw STA certificate") }
    assert_equal [ "Verified Coach", t(NOW), t("2026-12-14 09:00") ], [ badge, coach.id_checked_at, coach.verified_at ]
    assert_equal %w[id_checked given], coach.verifications.order(:created_at).pluck(:action)
  end

  test "nothing is given without a note, or for a certificate alone" do
    check(id: "1", certificate: "1", note: "")
    assert_match "Write what you checked", flash[:alert]
    check(certificate: "1", note: "Saw STA certificate")
    assert_equal "Tick \"ID\". A certificate alone gives no badge.", flash[:alert]
    check(note: "Had a call")
    assert_match "Tick \"ID\"", flash[:alert]
    assert_equal [ nil, 0 ], [ badge, coach.verifications.count ]
    delete "/admin/coaches/#{coach.id}/verification", params: { note: "No reason" }
    assert_equal "Daniel Reyes has no badge.", flash[:alert]
  end

  test "a coach verified under the old rule keeps the badge, says less to students, and staff are asked to check both" do
    coach.update!(verified_at: t("2026-11-01 09:00"))
    assert_equal "HiCoach has checked this coach.", Coach::Badge.for(coach).line
    get "/admin/coaches/#{coach.id}"
    assert_select "#badge", /no record that an ID and a coaching certificate were both checked/
    at_sample_time { check(id: "1", certificate: "1", note: "Saw both") }
    assert_equal [ t("2026-11-01 09:00"), t(NOW) ], coach.reload.values_at(:verified_at, :id_checked_at)
    assert_equal "HiCoach has checked this coach's ID and coaching certificate.", Coach::Badge.for(coach).line
  end

  test "a coach with the old app's mark keeps it with the ID alone, students read no more than is known, and the certificate can follow" do
    coach.update!(verified_at: t("2026-11-01 09:00"))
    at_sample_time { check(id: "1", note: "Saw passport") }
    assert_equal "Daniel Reyes's ID is checked.", flash[:notice]
    assert_equal [ t("2026-11-01 09:00"), t(NOW), "id_checked" ], [ *coach.reload.values_at(:verified_at, :id_checked_at), coach.verifications.sole.action ]
    assert_equal [ "Verified Coach", "HiCoach has checked this coach." ], Coach::Badge.for(coach).then { [ _1.label, _1.line ] }
    get "/admin/coaches/#{coach.id}"
    assert_select "#badge", /no record of a\s+coaching certificate/
    assert_select "#badge input[name=id]", 0
    check(id: "1", note: "Again")
    assert_equal "Tick \"Coaching certificate\" too. Daniel Reyes's ID is already checked.", flash[:alert]

    travel_to(t("2026-12-14 09:00")) { check(certificate: "1", note: "Saw STA certificate") }
    assert_equal "HiCoach has checked this coach's ID and coaching certificate.", Coach::Badge.for(coach.reload).line
    assert_equal t("2026-11-01 09:00"), coach.verified_at
    get "/admin/coaches/#{coach.id}"
    assert_select "#badge input[name=certificate]", 0
  end

  test "staff add points up to 5, the coach is hidden; removing one shows them again" do
    at_sample_time do
      4.times { post "/admin/coaches/#{coach.id}/penalty_points", params: { note: "Late cancellations reported by students" } }
      assert_not coach.reload.hidden_from_search?

      post "/admin/coaches/#{coach.id}/penalty_points", params: { note: "Another one" }
      assert_equal "Point added. Daniel Reyes has 5 points now, and is hidden from search.", flash[:notice]
      assert coach.reload.hidden_from_search?

      get "/admin/coaches", params: { view: "hidden" }
      assert_includes response.body, "/admin/coaches/#{coach.id}"

      point = coach.penalty_points.order(:created_at).last
      delete "/admin/coaches/#{coach.id}/penalty_points/#{point.id}", params: { note: "Added by mistake" }
      assert_equal "Point removed. Daniel Reyes has 4 points now.", flash[:notice]
      assert_not coach.reload.hidden_from_search?
      point.reload
      assert_equal [ @sam, "Added by mistake" ], [ point.removed_by, point.removed_note ]

      get "/admin/coaches", params: { view: "hidden" }
      assert_not_includes response.body, "/admin/coaches/#{coach.id}"
    end
  end

  test "a point moved from the old app shows its note with nobody's name, and can be removed" do
    at_sample_time do
      point = PenaltyPoint.new(coach_profile: coach, reason: "added_by_staff", note: "From the old app.", given_at: Time.current)
      point.save!(validate: false)

      get "/admin/coaches/#{coach.id}"
      assert_includes response.body, "From the old app."
      assert_not_includes response.body, "Added by"

      delete "/admin/coaches/#{coach.id}/penalty_points/#{point.id}", params: { note: "Agreed with the coach" }
      assert_equal "Point removed. Daniel Reyes has 0 points now.", flash[:notice]
    end
  end

  test "a point is added or removed only with a reason" do
    post "/admin/coaches/#{coach.id}/penalty_points", params: { note: "" }
    assert_equal "Write why the point is added.", flash[:alert]
    assert_equal 0, coach.penalty_points.count

    point = PenaltyPoint.create!(coach_profile: coach, lesson: lessons(:priya_next_sunday), reason: "cancelled_within_24_hours")
    delete "/admin/coaches/#{coach.id}/penalty_points/#{point.id}", params: { note: "" }
    assert_equal "Write why the point is removed.", flash[:alert]
    assert_nil point.reload.removed_at
  end

  test "a point two staff remove keeps the first one's name and reason" do
    point = coach.penalty_points.create!(reason: "added_by_staff", added_by: @sam, note: "Late", given_at: t(NOW))
    seen_before = PenaltyPoint.find(point.id)
    Admin::PenaltyPoints.new(coach, by: @sam).remove!(point, "Added by mistake")
    refused = assert_raises(Admin::Refused) { Admin::PenaltyPoints.new(coach, by: users(:lisa)).remove!(seen_before, "Mine") }
    assert_equal "That point was already removed.", refused.message
    assert_equal [ @sam.id, "Added by mistake" ], point.reload.values_at(:removed_by_id, :removed_note)

    assert_equal point, Admin::PenaltyPoints.new(coach, by: @sam).remove!(seen_before, "Added by mistake"), "Sam's own second press"
  end

  test "removing a coach's photo or video takes it down and deletes the file" do
    store = MediaStore.current = MediaStore::Fake.new
    coach.update!(photo_key: "coaches/#{coach.id}/photo.jpg", video_key: "coaches/#{coach.id}/video.mp4")

    # The coach changed it since the page was opened: the new one, which nobody looked at, stays.
    delete "/admin/coaches/#{coach.id}/media/video", params: { seen: "coaches/#{coach.id}/older.mp4" }
    assert_equal "Nothing was done: the coach changed this, after you opened it. Look at the video below first.", flash[:alert]
    assert_equal "coaches/#{coach.id}/video.mp4", coach.reload.video_key
    get "/admin/coaches/#{coach.id}"
    assert_select "form[action$='/media/video'] input[name=seen][value='#{coach.video_key}']"
    assert_equal [ "Remove Daniel Reyes's photo? It can't be undone. The coach can upload another.",
                   "Remove Daniel Reyes's video? It can't be undone. The coach can upload another." ], css_select("#media form").pluck("data-ask")

    delete "/admin/coaches/#{coach.id}/media/video"
    assert_redirected_to "/admin/coaches/#{coach.id}#media"
    assert_nil coach.reload.video_key
    assert_equal "coaches/#{coach.id}/photo.jpg", coach.photo_key
    assert_includes store.deleted, "coaches/#{coach.id}/video.mp4"

    delete "/admin/coaches/#{coach.id}/media/photo"
    assert_nil coach.reload.photo_key
  ensure
    MediaStore.current = MediaStore::Fake.new
  end

  test "a listing can be moved only when there is another sport to move it to" do
    CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    get "/admin/coaches/#{coach.id}"
    assert_select "#sports td", text: "HiCoach has no other sport yet."
    assert_select "#sports button", 0

    Sport.create!(name: "Padel")
    get "/admin/coaches/#{coach.id}"
    assert_select "#sports option", text: "Padel", count: 1
    assert_select "#sports button", text: "Move"
  end

  test "moving a coach's listing takes their lessons for that sport with it" do
    paddle = Sport.create!(name: "Paddle")
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach, sport: paddle, hourly_rate_cents: 9000)
    lesson = lessons(:priya_next_sunday)
    lesson.update_columns(sport_id: paddle.id)
    other = lessons(:alex_next_sunday)

    patch "/admin/coaches/#{coach.id}/sports/#{paddle.id}", params: { to_sport_id: padel.id }
    assert_equal "Daniel Reyes's Paddle listing is now Padel.", flash[:notice]
    assert_equal [ padel.id ], coach.coach_sports.where(sport_id: [ paddle.id, padel.id ]).pluck(:sport_id)
    assert_equal 9000, coach.coach_sports.find_by!(sport: padel).hourly_rate_cents
    assert_equal padel.id, lesson.reload.sport_id
    assert_equal sports(:tennis).id, other.reload.sport_id
  end

  test "moving a listing onto a sport the coach already teaches sends staff to compare the two" do
    padel = Sport.create!(name: "Padel")
    paddle = Sport.create!(name: "Paddle")
    CoachSport.create!(coach_profile: coach, sport: paddle)
    CoachSport.create!(coach_profile: coach, sport: padel)

    patch "/admin/coaches/#{coach.id}/sports/#{paddle.id}", params: { to_sport_id: padel.id }
    assert_match "already teaches Padel", flash[:alert]
    assert_redirected_to "/admin/sports/#{paddle.id}/compare?with=#{padel.id}#coach-#{coach.id}"
    assert_equal 2, coach.coach_sports.where(sport_id: [ paddle.id, padel.id ]).count
  end

  test "a coach who hasn't given a WhatsApp number: their page says to write by email" do
    sign_in_staff
    path = "/admin/coaches/#{coach_profiles(:daniel).id}"
    get path
    assert_not_includes response.body, "No WhatsApp number yet"
    users(:daniel).update!(whatsapp_number: nil)
    get path
    assert_includes response.body, "No WhatsApp number yet: write to them by email."
  end

  # P45: the shared-WhatsApp line is on a coach's page too.
  test "a coach's page shows when the WhatsApp number is on another account" do
    users(:daniel).update!(whatsapp_number: "+6591238888")
    other = User.create!(name: "Someone Else", email: "else@example.sg", whatsapp_number: "+6591238888")
    at_sample_time { get "/admin/coaches/#{coach.id}" }
    assert_select "#shared-whatsapp" do
      assert_select "a[href=?]", admin_student_path(other), text: "Someone Else"
    end
    assert_select "#shared-whatsapp", text: /else@example\.sg/
  end
end
