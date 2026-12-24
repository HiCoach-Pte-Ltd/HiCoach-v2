require "test_helper"
require Rails.root.join("db/seeds/sample_world")

# The example files in docs/api/examples are what the Flutter tests parse. Here the sample week is
# loaded the way `bin/rails db:seed` loads it, Daniel signs in over the API with his password, and
# each of the four coach list endpoints, and Chloe's reschedule picker, is called at Sat 12 Dec
# 2026, 8:45 am. Each answer must equal its example file, apart from ids and the host of photo URLs. (The per-endpoint tests check the
# fixtures against the same files; this checks the seed.)
class ExamplesApiTest < ActionDispatch::IntegrationTest
  EXAMPLES = Rails.root.join("..", "docs", "api", "examples")
  PASSWORD = "sample-only-password"

  def example(name) = JSON.parse(EXAMPLES.join(name).read)

  # Drops every "id" and the news mark, which is made from the login's id, and keeps only the path of every "*photo_url".
  def comparable(value)
    case value
    when Hash
      value.except("id", "news_mark").to_h { |k, v| [ k, k.end_with?("photo_url") && v ? URI(v).path : comparable(v) ] }
    when Array then value.map { comparable(_1) }
    else value
    end
  end

  def get_as_daniel(path, **params)
    post "/api/v1/sessions", params: { email: SampleWorld::COACH_EMAIL, password: PASSWORD }, as: :json
    assert_response :created
    travel_to(t("2026-12-12 08:45")) { get path, params: params, headers: bearer(response.parsed_body.fetch("token")) }
    assert_response :ok
    response.parsed_body
  end

  setup { SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 12), coach_password: PASSWORD) }

  {
    "coach_home.json" => "/api/v1/coach/home",
    "coach_schedule.json" => "/api/v1/coach/schedule",
    "coach_requests.json" => "/api/v1/coach/requests",
    "coach_lessons.json" => "/api/v1/coach/lessons"
  }.each do |file, path|
    test "#{path} from the seeded sample week equals #{file}" do
      # Home's `setup` shows a coach who is set up; the sample week's Daniel still lacks a video.
      skip_setup = ->(body) { file == "coach_home.json" ? body.except("setup") : body }
      assert_equal skip_setup.call(comparable(example(file))), skip_setup.call(comparable(get_as_daniel(path)))
    end
  end

  test "Chloe's reschedule picker from the seeded sample week equals coach_reschedule_options.json" do
    chloe = Lesson.joins(:learner).find_by!(learners: { name: "Chloe" }, starts_at: t("2026-12-12 11:00"))
    picker = get_as_daniel("/api/v1/coach/lessons/#{chloe.id}/reschedule_options", from: "2026-12-13", scope: "this_lesson")
    assert_equal comparable(example("coach_reschedule_options.json")), comparable(picker)
  end
end
