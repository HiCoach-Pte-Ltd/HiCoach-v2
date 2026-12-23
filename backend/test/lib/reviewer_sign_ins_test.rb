require "test_helper"
require "rake"
require Rails.root.join("db/seeds/reviewer_sign_ins")

# bin/rails reviewers:reset: the two sign-ins for the app stores' reviewers.
class ReviewerSignInsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  KEYS = %w[REVIEW_COACH_PASSWORD REVIEW_STUDENT_PASSWORD].freeze
  BOTH = { REVIEW_COACH_PASSWORD: "coach-pass-1", REVIEW_STUDENT_PASSWORD: "student-pass-1" }.freeze

  setup do
    travel_to t("2026-12-12 08:45")
    Rails.application.load_tasks unless Rake::Task.task_defined?("reviewers:reset")
    @saved = KEYS.to_h { [ _1, ENV[_1] ] }
  end

  teardown { @saved.each { |key, value| ENV[key] = value } }

  def run_task(**env)
    KEYS.each { ENV[_1] = env[_1.to_sym] }
    Rake::Task["reviewers:reset"].reenable
    Rake::Task["reviewers:reset"].invoke
  end

  def reset(**env) = capture_io { run_task(**env) }.first
  def refused(**env) = capture_io { assert_raises(SystemExit) { run_task(**env) } }.last

  def coach = CoachProfile.joins(:user).find_by!(users: { email: "coach@app-review.example" })
  def lessons = Lesson.where(coach_profile: coach).order(:starts_at)
  def student = User.find_by!(email: "student@app-review.example")

  def sign_in(email, password)
    post "/api/v1/sessions", params: { email: email, password: password }, as: :json
    assert_response :created, response.body
    { "Authorization" => "Bearer #{response.parsed_body["token"]}" }
  end

  test "refuses without both passwords, with a short one or with one for both, and changes nothing" do
    assert_no_difference([ "User.count", "Lesson.count" ]) do
      [ {}, BOTH.except(:REVIEW_STUDENT_PASSWORD), { **BOTH, REVIEW_COACH_PASSWORD: "short" } ].each do |env|
        assert_match "Set REVIEW_COACH_PASSWORD and REVIEW_STUDENT_PASSWORD, each 8 characters or more", refused(**env)
      end
      assert_match "two different passwords", refused(REVIEW_COACH_PASSWORD: "same-pass-1", REVIEW_STUDENT_PASSWORD: "same-pass-1")
    end
  end

  test "both sign in and have something to look at; the passwords are never printed" do
    said = reset(**BOTH)
    assert_match "coach@app-review.example and student@app-review.example", said
    BOTH.each_value { assert_no_match _1, said }

    as_coach = sign_in("coach@app-review.example", "coach-pass-1")
    get "/api/v1/coach/packages", headers: as_coach
    assert_response :success
    assert_equal %w[completed completed confirmed waiting_for_coach], lessons.limit(4).pluck(:status)
    assert_equal [ 10, "active" ], coach.packages.pick(:hours, :status)

    # The app opens on its own screens, not on the question for a number.
    assert_empty User.where(id: [ coach.user_id, student.id ], whatsapp_number: nil)

    as_student = sign_in("student@app-review.example", "student-pass-1")
    get "/api/v1/student/lessons", headers: as_student
    assert_response :success
    assert_equal 5, Conversation.find_by!(coach_profile: coach, person: student).messages.count
  end

  test "a review a month later still finds a lesson ahead and a request to answer" do
    reset(**BOTH)
    travel_to t("2027-01-12 08:45")
    LapseRequestsJob.perform_now
    assert lessons.where(status: "confirmed").where("starts_at > ?", Time.current).exists?
    assert lessons.where(status: "waiting_for_coach").exists?
  end

  test "with no card and payments on, the student confirms each lesson the coach sent, a month later too" do
    reset(**BOTH)
    travel_to t("2027-01-12 08:45")
    as_student = sign_in("student@app-review.example", "student-pass-1")
    links = LessonLink.where(coach_profile: coach).to_a
    assert_equal 2, links.size
    assert_nil student.usable_card(Date.current)
    links.each do |link|
      with_payments { post "/api/v1/student/lesson_links/#{link.display_code}/accept", headers: as_student, as: :json }
      assert_response :success, response.body
      assert_equal [ "confirmed", 60 ], link.lesson.reload.values_at(:status, :reserved_credit_minutes)
    end
    assert_empty CardPayment.where(payer: student)
  end

  test "a review a month later still finds a lesson ahead and a request to answer" do
    reset(**BOTH)
    travel_to t("2027-01-12 08:45")
    LapseRequestsJob.perform_now
    assert lessons.where(status: "confirmed").where("starts_at > ?", Time.current).exists?
    assert lessons.where(status: "waiting_for_coach").exists?
  end

  test "the coach is not in Find a coach, but the student's screens reach their page" do
    reset(**BOTH)
    assert Requests::Book.open?(coach), "a coach who could be booked"
    assert_not_includes Explore::Listed.coaches, coach
    assert_not Explore::Listed.shown?(coach, Time.current)
    get "/#{coach.slug}"
    assert_response :success
  end

  test "every lesson is paid with credit, with hours left for the two the coach sent and two more, and the coach earns nothing" do
    reset(**BOTH)
    assert_equal [ 60 ], lessons.where.not(status: "waiting_for_student").pluck(:reserved_credit_minutes).uniq
    assert_equal 240, CreditBatch.find_by!(payer: student).left_minutes
    assert_empty CoachEarning.where(coach_profile: coach)
    assert_empty CardPayment.where(payer: student)
  end

  test "nothing is sent while it runs, and no mail goes to the two later" do
    assert_no_enqueued_jobs { assert_no_emails { reset(**BOTH) } }
    assert_not Import::V1::Quiet.muted?
    assert_not Emails.reminds?(student)
    assert_not Emails.reminds?(coach.user)
    assert Emails.reminds?(users(:priya))
  end

  test "run again it starts both afresh with the new passwords, even after one closed or was changed, and touches nobody else" do
    reset(**BOTH)
    Identity::Access.shut!(student, :closed_at, now: Time.current)
    lessons.last.update!(status: "cancelled")
    old = [ student.id, coach.id ]
    before = [ User.count, Lesson.count, Learner.count, Message.count, CreditBatch.count, CoachProfile.count ]
    travel_to t("2026-12-20 08:45")
    reset(REVIEW_COACH_PASSWORD: "coach-pass-2", REVIEW_STUDENT_PASSWORD: "student-pass-2")

    assert_equal before, [ User.count, Lesson.count, Learner.count, Message.count, CreditBatch.count, CoachProfile.count ]
    assert_empty old & [ student.id, coach.id ]
    assert_equal t("2027-01-27 10:00"), lessons.where(status: "confirmed").maximum(:starts_at)
    sign_in("student@app-review.example", "student-pass-2")
    post "/api/v1/sessions", params: { email: "coach@app-review.example", password: "coach-pass-1" }, as: :json
    assert_response :unauthorized
  end

  test "it stops, changing nothing, once real money or somebody else is on the two sign-ins" do
    reset(**BOTH)
    id = student.id
    chat = Conversation.create!(coach_profile: coach, person: users(:priya))
    assert_match(/Somebody else has something with these sign-ins \(.*conversations/, refused(**BOTH))
    chat.destroy!

    CoachEarning.create!(coach_profile: coach, amount_cents: 100, source: "lesson_charge", earned_at: Time.current, lesson: lessons.first)
    assert_match "Real money or a real card is on these sign-ins (coach_earnings)", refused(**BOTH)
    assert_equal id, student.id
  end
end
