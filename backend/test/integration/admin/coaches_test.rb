require "test_helper"
require_relative "admin_test_helper"

# Coaches in the admin panel (spec, Decided by Joshua 9 Dec 2026): the verified badge with a note,
# penalty points staff add and remove, removing a photo or video, and moving a coach's listing.
class AdminCoachesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NOW = "2026-12-12 12:00"

  def coach = coach_profiles(:daniel)
  def at_sample_time(&) = travel_to(t(NOW), &)

  setup { @sam = sign_in_staff }

  test "the coach list and a coach's page" do
    get "/admin/coaches"
    assert_response :ok
    assert_includes response.body, "/admin/coaches/#{coach.id}"

    get "/admin/coaches", params: { q: "daniel" }
    assert_includes response.body, "/admin/coaches/#{coach.id}"
    assert_not_includes response.body, "/admin/coaches/#{coach_profiles(:mei).id}"

    get "/admin/coaches/#{coach.id}"
    assert_response :ok
    assert_includes response.body, "Daniel Reyes"
    assert_includes response.body, "Penalty points: 0 now"
  end

  test "verifying a coach records who, when and what they checked; taking it away needs a reason" do
    at_sample_time { post "/admin/coaches/#{coach.id}/verification", params: { note: "Saw ID and coaching certificate" } }
    assert_redirected_to "/admin/coaches/#{coach.id}#badge"
    assert_equal "Daniel Reyes is verified.", flash[:notice]
    assert_equal t(NOW), coach.reload.verified_at
    given = coach.verifications.sole
    assert_equal [ "given", @sam, "Saw ID and coaching certificate" ], [ given.action, given.staff, given.note ]

    delete "/admin/coaches/#{coach.id}/verification", params: { note: " " }
    assert_equal "Write why the badge is taken away.", flash[:alert]
    assert coach.reload.verified?

    travel_to(t("2026-12-13 09:00")) { delete "/admin/coaches/#{coach.id}/verification", params: { note: "Certificate was not genuine" } }
    assert_not coach.reload.verified?
    assert_equal %w[given taken_away], coach.verifications.order(:created_at).pluck(:action)

    get "/admin/coaches/#{coach.id}"
    assert_includes response.body, "Certificate was not genuine"
  end

  test "verifying without saying what was checked is refused" do
    post "/admin/coaches/#{coach.id}/verification", params: { note: "" }
    assert_match "Write what you checked", flash[:alert]
    assert_not coach.reload.verified?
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

  test "a point is added or removed only with a reason" do
    post "/admin/coaches/#{coach.id}/penalty_points", params: { note: "" }
    assert_equal "Write why the point is added.", flash[:alert]
    assert_equal 0, coach.penalty_points.count

    point = PenaltyPoint.create!(coach_profile: coach, lesson: lessons(:priya_next_sunday), reason: "cancelled_within_24_hours")
    delete "/admin/coaches/#{coach.id}/penalty_points/#{point.id}", params: { note: "" }
    assert_equal "Write why the point is removed.", flash[:alert]
    assert_nil point.reload.removed_at
  end

  test "removing a coach's photo or video takes it down and deletes the file" do
    store = MediaStore.current = MediaStore::Fake.new
    coach.update!(photo_key: "coaches/#{coach.id}/photo.jpg", video_key: "coaches/#{coach.id}/video.mp4")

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
end
