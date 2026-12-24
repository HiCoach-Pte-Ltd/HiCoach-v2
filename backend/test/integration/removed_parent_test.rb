require "test_helper"

# Lisa removes Tom as Chloe's parent as he presses a button about one of Chloe's lessons: his page or screen was found
# for him, and he is removed before his change has the coach's lock. Nothing changes, and he is told why, on
# hicoach.app and in the app. Sat 12 Dec 2026, 8:45 am.
class RemovedParentTest < ActionDispatch::IntegrationTest
  setup do
    travel_to t("2026-12-12 08:45")
    @tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), @tom, now: Time.current)
  end

  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def daniel = coach_profiles(:daniel)
  def dec_19 = lessons(:chloe_dec_19)
  def times = [ "2026-12-13T09:00:00+08:00" ]
  def told = "You're no longer Chloe's parent on HiCoach. To book for Chloe or change anything of Chloe's, ask another of Chloe's parents for a link."

  def sign_in_tom = post("/auth/password", params: { email: @tom.email, password: "correct-horse", return_to: "/home" })

  def tom_headers
    post "/api/v1/sessions", params: { email: @tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # Tom's own request to move the lesson, Daniel's, a booking and a weekly request that wait for Daniel, and a week
  # Daniel's holiday skips: what each change is about, on the web and in the app.
  def changes
    mine = Reschedules::Ask.new(@tom, dec_19, times: [ t("2026-12-16 07:00") ], now: Time.current).call
    daniels = Reschedules::Propose.new(daniel, lessons(:chloe_jan_2), starts_at: t("2027-01-03 09:00"), now: Time.current).call
    about = { coach_profile: daniel, sport: sports(:tennis), learner: chloe, payer: lisa, status: "waiting_for_coach", rate_cents: 8000 }
    booking = Lesson.create!(**about, created_via: "student_booking", cancellation_window_hours: 24,
                                      starts_at: t("2026-12-16 19:30"), ends_at: t("2026-12-16 20:30"))
    weekly = RecurringSeries.create!(**about, weekday: 3, start_minute: 420, duration_minutes: 60, starts_on: Date.new(2026, 12, 16),
                                              location_name: "Condo court", court_booker: "student")
    week = SkippedWeeks.for_user(lisa, now: Time.current).find { _1.starts_at == t("2026-12-26 11:00") }
    [ [ "/home/lessons/#{dec_19.id}/cancel", "lessons/#{dec_19.id}/cancel", { scope: "this_lesson" } ],
      [ "/home/lessons/#{lessons(:chloe_today).id}/move", "lessons/#{lessons(:chloe_today).id}/move", { times: times } ],
      [ "/home/lessons/#{dec_19.id}/requests/#{mine.id}/take_back", "lessons/#{dec_19.id}/requests/#{mine.id}/take_back", {} ],
      [ "/home/lessons/#{lessons(:chloe_jan_2).id}/requests/#{daniels.id}/accept", "lessons/#{lessons(:chloe_jan_2).id}/requests/#{daniels.id}/accept", {} ],
      [ "/home/lessons/#{booking.id}/take_back", "lessons/#{booking.id}/take_back", {} ],
      [ "/home/requests/#{weekly.id}/take_back", "weekly_requests/#{weekly.id}/take_back", {} ],
      [ "/home/weeks/#{week.id}", "skipped_weeks/#{week.id}", { times: times } ] ]
  end

  # Of Chloe's lessons; the notices about Tom joining and leaving are the test's own.
  def state
    [ Lesson.where(learner: chloe), RecurringSeries.where(learner: chloe), RescheduleRequest.all ].map { |things| things.order(:id).pluck(:id, :status) } +
      [ Cancellation.count, Notification.where.not(kind: %w[parent_joined parent_removed]).count ]
  end

  # Lisa removes Tom just before the block's change gets the coach's lock.
  def removed_as_he_presses(&)
    lock = CoachLock.method(:with)
    removed = false
    first = lambda do |coach, &change|
      ParentLinks.remove(lisa, chloe, @tom.id) if !removed && (removed = true)
      lock.call(coach, &change)
    end
    CoachLock.stub(:with, first, &)
    assert removed, "the change never asked for the coach's lock"
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), @tom, now: Time.current)
  end

  test "on hicoach.app: every change of a lesson of Chloe's is refused on his Home, which says why" do
    all, before = changes, state
    sign_in_tom
    all.each do |path, _, params|
      removed_as_he_presses { post path, params: params }
      assert_redirected_to "/home", path
      follow_redirect!
      assert_select ".web-error", { text: told }, path
      assert_equal before, state, path
    end
  end

  test "in the app: every change of a lesson of Chloe's is refused, saying why" do
    all, before = changes, state
    headers = tom_headers
    all.each do |_, path, params|
      removed_as_he_presses { post "/api/v1/student/#{path}", params: params, headers: headers, as: :json }
      assert_response :conflict, path
      assert_equal({ "code" => "not_parent", "message" => told }, response.parsed_body["error"], path)
      assert_equal before, state, path
    end
  end
end
