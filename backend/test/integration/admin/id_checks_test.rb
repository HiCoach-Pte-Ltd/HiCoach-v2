require "test_helper"
require_relative "admin_test_helper"

# Staff check the pictures of a coach's ID (Admin::IdCheck; D132, Joshua, 26 Dec 2026). The pictures are made up.
class AdminIdChecksTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def coach = coach_profiles(:daniel)
  def page = "/admin/coaches/#{coach.id}/id_check"
  def pictures = IdPicture.waiting.where(coach_profile: coach).order(side: :desc)
  def picture_paths = pictures.map { "#{page}/pictures/#{_1.id}" }

  setup do
    travel_to t("2026-12-12 12:00")
    @store = MediaStore.current = MediaStore::Fake.new
    ids = %w[front back].map do |side|
      IdPicture.create!(coach_profile: coach, side: side, key: "ids/#{side}.jpg", content_type: "image/jpeg", sent_at: Time.current).tap do |picture|
        @store.put(picture.key, byte_size: 5000, content_type: "image/jpeg", start: "\xFF\xD8\xFF#{side}".b)
      end
    end
    @seen = ids.map(&:id)
  end
  teardown { MediaStore.current = MediaStore::Fake.new }

  test "nobody but signed-in staff opens the page or a picture" do
    [ page, *picture_paths ].each do |path|
      get path
      assert_redirected_to "/admin/sign_in"
      get path, headers: auth(:daniel)
      assert_redirected_to "/admin/sign_in"
    end
    post page, params: { seen: @seen }
    assert_nil coach.reload.id_checked_at

    sign_in_staff
    get picture_paths.first
    assert_response :ok
    StaffMember.update_all(removed_at: Time.current)
    get picture_paths.first
    assert_redirected_to "/admin/sign_in"
  end

  test "the page shows both pictures beside the name and the steps, and says who opened it" do
    sam = sign_in_staff
    get page
    assert_response :ok
    assert_equal picture_paths, css_select(".admin-id-picture").pluck("src")
    assert_select "#steps strong", "Daniel Reyes"
    assert_select "#steps a[href='https://ienquiry.ica.gov.sg/home.do'][rel~=noreferrer]"
    assert_no_match(/storage\.example|ids\/front/, response.body)
    assert_equal [ sam.id, coach.id, "Opened the pictures of the ID" ], StaffAction.sole.values_at(:staff_id, :coach_profile_id, :words)

    picture_paths.zip(%w[front back]).each do |path, side|
      get path
      assert_equal [ "\xFF\xD8\xFF#{side}".b, "image/jpeg", "no-store", "nosniff" ],
                   [ response.body.b, response.media_type, response.headers["Cache-Control"], response.headers["X-Content-Type-Options"] ]
    end
    get "/admin/coaches/#{coach_profiles(:mei).id}/id_check/pictures/#{@seen.first}"
    assert_response :not_found
  end

  test "Payouts, the menu and the coach's page say that they wait" do
    sign_in_staff
    get "/admin/payouts"
    assert_select "#ids li", /Daniel Reyes: sent Sat 12 Dec 2026, 12:00 pm/
    assert_select "#ids a[href='#{page}']"
    assert_select "#admin-nav a", "Payouts (#{Payouts::List.waiting_count(Time.current) + 1})"
    get "/admin/coaches/#{coach.id}"
    assert_select "#badge a[href='#{page}']", "Check the ID"
  end

  test "the ID is fine: recorded, deleted, and nothing left to open" do
    sam = sign_in_staff
    paths = picture_paths
    post page, params: { seen: @seen }
    assert_equal [ "Pick which card it is and who you checked it with.", nil ], [ flash[:alert], coach.reload.id_checked_at ]
    post page, params: { seen: @seen, card: "pass_mom" }
    assert_equal "Daniel Reyes's ID is checked.", flash[:notice]
    assert_equal [ Time.current, "id_checked", sam.id ], [ coach.reload.id_checked_at, *coach.verifications.sole.values_at(:action, :staff_id) ]
    assert_equal "Work pass, checked with MOM. The name and the face match.", coach.verifications.sole.note
    assert_equal %w[ids/back.jpg ids/front.jpg], @store.deleted.sort
    get paths.first
    assert_response :not_found
    get page
    assert_redirected_to "/admin/coaches/#{coach.id}#badge"
    get "/admin/payouts"
    assert_select "#ids", 0
  end

  test "a picture that is done with doesn't open, even while the bucket couldn't delete it" do
    sign_in_staff
    paths = picture_paths
    @store.define_singleton_method(:delete) { |_| raise MediaStore::Unavailable, "down" }
    post page, params: { seen: @seen, card: "nric" }
    assert_equal 2, IdPicture.where(id: @seen).size
    paths.each do |path|
      get path
      assert_response :not_found
    end
  end

  test "the second of two staff reads why nothing was decided" do
    sign_in_staff
    delete page, params: { seen: @seen, note: "The back is blurred." }
    post page, params: { seen: @seen, card: "nric" }
    2.times { follow_redirect! }
    assert_select "[role=alert]", /someone else checked them/
    assert_nil coach.reload.id_checked_at
    get page
    follow_redirect!
    assert_select "[role=alert]", "No picture of an ID waits here."
  end

  test "ask again needs a reason, and the coach's page shows it" do
    sign_in_staff
    delete page, params: { seen: @seen, note: " " }
    assert_equal "Write what the coach should send instead. They read it.", flash[:alert]
    assert_equal 2, pictures.size
    delete page, params: { seen: @seen, note: "The back is blurred." }
    assert_equal [ 0, 2 ], [ pictures.size, @store.deleted.size ]
    get "/admin/coaches/#{coach.id}"
    assert_select "#badge li", /New pictures of the ID asked for by Sam Staff, .*: The back is blurred\./
  end
end
