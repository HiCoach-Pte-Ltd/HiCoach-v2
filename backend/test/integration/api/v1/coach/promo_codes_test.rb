require "test_helper"

# /api/v1/coach/promo_codes: Daniel's own promo codes (slice 11, piece 12; spec, "Promo codes"): he makes one,
# sees what it brings and how often it was used, and stops it.
class Api::V1::Coach::PromoCodesTest < ActionDispatch::IntegrationTest
  setup do
    travel_to t("2026-12-22 10:00")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  FIELDS = { code: "summer 10", percent_off: 50, weekly: "first" }.freeze

  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def make(headers: auth(:daniel), **fields) = post("/api/v1/coach/promo_codes", params: FIELDS.merge(fields), headers: headers, as: :json)
  def preview(**params) = get("/api/v1/coach/promo_codes/preview", params: params, headers: auth(:daniel))
  def refused(status, code, message)
    assert_response status
    assert_equal [ code, message ], body["error"].values_at("code", "message")
  end

  test "Daniel makes a code and reads it on his screen, with what a lesson then brings him" do
    get "/api/v1/coach/promo_codes", headers: auth(:daniel)
    assert_response :ok
    assert_equal [], body["codes"]
    assert_equal [ "Promo codes", "No codes yet", "New code" ], body.values_at("title", "empty_line", "add_label")

    make(packages: true, new_students_only: true, max_uses: 10, ends_on: "2027-01-31")
    assert_response :created
    assert_matches_example "coach_promo_codes.json", body
    code = daniel.promo_codes.sole
    assert_equal [ "SUMMER10", 50, nil, true, 1, true, 10, Date.new(2027, 1, 31), daniel.user ],
                 [ code.code, code.percent_off, code.amount_off_cents, code.packages, code.weekly_weeks,
                   code.new_students_only, code.max_uses, code.ends_on, code.created_by ]
    assert_equal({ "id" => code.id, "code" => "SUMMER10", "discount_line" => "50% off", "covers_line" => "Lessons and packages",
                   "lines" => [ "On a weekly lesson: the first lesson only", "New students only" ],
                   "used_line" => "Used 0 of 10 times",
                   "receive_line" => "With this code a 1-hour lesson at S$80 costs your student S$40. " \
                                     "You receive S$37.56 after HiCoach's S$2.44 fee (3.6% + S$1).",
                   "state" => "running", "state_line" => "Can be typed until Sun 31 Jan", "can_stop" => true }, body["codes"].sole)
  end

  test "the preview's figures come from Fees: a percentage, an amount, a free lesson and the smallest payment" do
    preview(percent_off: 50)
    assert_response :ok
    assert_equal "50% off", body["discount_line"]
    assert_includes body["receive_line"], "costs your student #{Copy.money(4000)}. You receive #{Copy.money(Fees.now.coach_receives_cents(4000))} " \
                                          "after HiCoach's #{Copy.money(Fees.now.fee_cents(4000))} fee"

    preview(amount_off_cents: 1050)
    assert_equal "S$10.50 off", body["discount_line"]
    assert_includes body["receive_line"], "costs your student S$69.50. You receive S$65.99 after HiCoach's S$3.51 fee"

    preview(percent_off: 100)
    assert_equal "With this code a 1-hour lesson at S$80 is free for your student, and you receive nothing for it.", body["receive_line"]

    preview(amount_off_cents: 7950)
    assert_equal "With this code a 1-hour lesson at S$80 costs your student S$1.04 (HiCoach doesn't allow a payment below S$1.04). " \
                 "You receive S$0 after HiCoach's S$1.04 fee (3.6% + S$1).", body["receive_line"]

    # HiCoach's limit of S$80 is for HiCoach's own codes, never for the coach's.
    daniel.coach_sports.update_all(hourly_rate_cents: 12_000)
    preview(percent_off: 100)
    assert_equal "With this code a 1-hour lesson at S$120 is free for your student, and you receive nothing for it.", body["receive_line"]
    preview(amount_off_cents: 10_000)
    assert_includes body["receive_line"], "costs your student S$20."

    preview(percent_off: "12.5")
    refused 422, "promo_discount", "Pick a whole percentage from 1 to 100, or an amount off from S$1 to S$1,000."
    preview(percent_off: 0)
    refused 422, "promo_discount", "Pick a whole percentage from 1 to 100, or an amount off from S$1 to S$1,000."
    preview(percent_off: 10, amount_off_cents: 500)
    refused 422, "promo_discount", "Pick a whole percentage from 1 to 100, or an amount off from S$1 to S$1,000."
    assert_equal 0, PromoCode.count
  end

  test "a coach with two sports reads the first sport's lesson, and one with no rate reads no line" do
    CoachSport.create!(coach_profile: daniel, sport: Sport.create!(name: "Golf"), hourly_rate_cents: 12_000, created_at: 1.day.from_now)
    CoachSport.create!(coach_profile: daniel, sport: Sport.create!(name: "Yoga"), hourly_rate_cents: 6000, created_at: 2.days.from_now)
    preview(percent_off: 10)
    assert_includes body["receive_line"], "a 1-hour tennis lesson at S$80 costs your student S$72."

    daniel.coach_sports.update_all(hourly_rate_cents: nil)
    preview(percent_off: 10)
    assert_nil body["receive_line"]
  end

  test "what Daniel typed wrong is refused in words, and nothing is saved" do
    { { code: "abc" } => %w[promo_word],
      { code: 12_345 } => %w[promo_word],
      { percent_off: 101 } => %w[promo_discount],
      { percent_off: "half" } => %w[promo_discount],
      { percent_off: 12.5 } => %w[promo_discount],
      { percent_off: nil, amount_off_cents: 100_001 } => %w[promo_discount],
      { percent_off: nil, amount_off_cents: 99 } => %w[promo_discount],
      { amount_off_cents: 500 } => %w[promo_discount],
      { weekly: "weeks", weeks: 53 } => %w[promo_weekly],
      { weekly: nil } => %w[promo_weekly],
      { max_uses: 0 } => %w[promo_uses],
      { max_uses: 1_000_001 } => %w[promo_uses],
      { ends_on: "2026-12-21" } => %w[promo_day],
      { ends_on: "soon" } => %w[promo_day],
      { ends_on: "20270131" } => %w[promo_day],
      { ends_on: "2027-01-31#{'0' * 200}" } => %w[promo_day],
      { new_students_only: "true" } => %w[promo_flag],
      { packages: 1 } => %w[promo_flag]
    }.each do |fields, (code)|
      make(**fields)
      refused 422, code, Copy.refusal(code)
    end
    assert_equal 0, PromoCode.count
  end

  test "the edges are taken: today as the last day, the largest amount and uses, numbers as text, each weekly choice" do
    make(code: "EDGE1", percent_off: nil, amount_off_cents: 100_000, max_uses: 1_000_000, ends_on: "2026-12-22", weekly: "every")
    assert_response :created
    make(code: "EDGE2", percent_off: "25", weekly: "weeks", weeks: "4", max_uses: "3", packages: false)
    assert_response :created
    make(code: "EDGE3", ends_on: "2028-01-05")
    assert_response :created

    edge1, edge2 = daniel.promo_codes.find_by!(code: "EDGE1"), daniel.promo_codes.find_by!(code: "EDGE2")
    assert_equal [ 100_000, 1_000_000, Date.new(2026, 12, 22), nil, false, false ],
                 [ edge1.amount_off_cents, edge1.max_uses, edge1.ends_on, edge1.weekly_weeks, edge1.packages, edge1.new_students_only ]
    assert_equal [ 25, 4, 3 ], [ edge2.percent_off, edge2.weekly_weeks, edge2.max_uses ]
    shown = body["codes"].index_by { _1["code"] }
    assert_equal [ "On a weekly lesson: every lesson" ], shown["EDGE1"]["lines"]
    assert_equal "Can be typed until Tue 22 Dec", shown["EDGE1"]["state_line"]
    assert_equal [ "On a weekly lesson: the first 4 weeks" ], shown["EDGE2"]["lines"]
    assert_equal "Can be typed until 5 Jan 2028", shown["EDGE3"]["state_line"]
  end

  test "a word Daniel or HiCoach already has is refused; another coach may use Daniel's word" do
    make
    assert_response :created
    # The same code with the same terms is the one just made, its answer lost.
    assert_same_when_sent_again
    make(code: "SUMMER10", percent_off: 10)
    refused 422, "promo_taken", "That word is already a code. Pick another."

    PromoCode.create!(code: "HICOACH5", percent_off: 5)
    make(code: "hicoach5")
    refused 422, "promo_taken", "That word is already a code. Pick another."
    assert_equal 1, daniel.promo_codes.count

    make(headers: auth(:other_coach))
    assert_response :created
    assert_equal %w[SUMMER10], coach_profiles(:mei).promo_codes.pluck(:code)
    assert_equal 1, body["codes"].size

    get "/api/v1/coach/promo_codes", headers: auth(:daniel)
    assert_equal [ daniel.promo_codes.sole.id ], body["codes"].pluck("id")
  end

  test "Daniel stops his code, twice is fine, and another coach's code is not found" do
    make
    code = daniel.promo_codes.sole
    code.uses.create!(user: users(:lisa))
    code.uses.create!(user: users(:marcus), given_back_at: Time.current)

    get "/api/v1/coach/promo_codes", headers: auth(:daniel)
    assert_equal [ "Used once", "Running", true ], body["codes"].sole.values_at("used_line", "state_line", "can_stop")

    2.times do
      delete "/api/v1/coach/promo_codes/#{code.id}", headers: auth(:daniel)
      assert_response :ok
      assert_equal [ "stopped", "Stopped on Tue 22 Dec", false ], body["codes"].sole.values_at("state", "state_line", "can_stop")
    end
    assert_equal t("2026-12-22 10:00"), code.reload.stopped_at

    delete "/api/v1/coach/promo_codes/#{code.id}", headers: auth(:other_coach)
    refused 404, "not_found", "That isn't one of your codes."
    hicoach = PromoCode.create!(code: "HICOACH5", percent_off: 5)
    delete "/api/v1/coach/promo_codes/#{hicoach.id}", headers: auth(:daniel)
    refused 404, "not_found", "That isn't one of your codes."
    assert_nil hicoach.reload.stopped_at
  end

  test "a code whose uses are all taken says so until one is given back" do
    code = daniel.promo_codes.create!(code: "FIRSTONE", percent_off: 10, max_uses: 1, ends_on: Date.new(2027, 1, 31))
    said = lambda do
      get "/api/v1/coach/promo_codes", headers: auth(:daniel)
      body["codes"].sole.values_at("used_line", "state", "state_line", "can_stop")
    end
    assert_equal [ "Used 0 of 1 time", "running", "Can be typed until Sun 31 Jan", true ], said.call

    use = code.uses.create!(user: users(:lisa))
    assert_equal [ "Used 1 of 1 time", "running", "All its uses are taken", true ], said.call

    use.update!(given_back_at: Time.current)
    assert_equal "Can be typed until Sun 31 Jan", said.call[2]
  end

  test "a code past its last day reads as ended, and 20 running codes is the most" do
    daniel.promo_codes.create!(code: "OLDCODE", percent_off: 10, ends_on: Date.new(2026, 12, 21))
    get "/api/v1/coach/promo_codes", headers: auth(:daniel)
    assert_equal [ "ended", "Ended on Mon 21 Dec", false ], body["codes"].sole.values_at("state", "state_line", "can_stop")

    20.times { daniel.promo_codes.create!(code: "CODE#{_1 + 10}", percent_off: 10) }
    make
    refused 409, "promo_limit", "You have 20 codes running. Stop one before making another."
    daniel.promo_codes.find_by!(code: "CODE10").update!(stopped_at: Time.current)
    make
    assert_response :created
  end

  test "the codes students can type come first, and one with every use taken says so and can be stopped" do
    make_code = ->(code, **fields) { daniel.promo_codes.create!(code:, percent_off: 10, **fields) }
    make_code.("RUNNING1")
    full = make_code.("FULL1", max_uses: 1)
    full.uses.create!(user: users(:lisa))
    make_code.("ENDED1", ends_on: Date.new(2026, 12, 21))
    travel 1.minute
    make_code.("STOPPED1", stopped_at: Time.current)
    make_code.("RUNNING2")

    get "/api/v1/coach/promo_codes", headers: auth(:daniel)
    assert_equal %w[RUNNING2 RUNNING1 FULL1 ENDED1 STOPPED1], body["codes"].pluck("code")
    assert_equal [ true, true, false, false, false ], body["codes"].map { _1["receive_line"].present? }
    assert_equal [ "running", "All its uses are taken", "Used 1 of 1 time", true ],
                 body["codes"][2].values_at("state", "state_line", "used_line", "can_stop")

    full.uses.sole.update!(given_back_at: Time.current)
    get "/api/v1/coach/promo_codes", headers: auth(:daniel)
    assert_equal "Running", body["codes"].find { _1["code"] == "FULL1" }["state_line"]
  end

  test "a student, and nobody signed in, get no promo codes screen" do
    get "/api/v1/coach/promo_codes", headers: auth(:lisa)
    assert_response :forbidden
    get "/api/v1/coach/promo_codes"
    assert_response :unauthorized
  end
end
