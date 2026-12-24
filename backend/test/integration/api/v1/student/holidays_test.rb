require "test_helper"

# "Holidays" in the app (piece A9, 3, server part): hicoach.app/account/holidays as JSON, through the same
# services (StudentHolidays::Plan, Set and Change) and sentences. Sat 12 Dec 2026, 8:45 am: Lisa Moh pays for
# her daughter Chloe's Saturday 11:00 am lessons with Daniel: today, Sat 19 Dec and Sat 2 Jan are made, Sat 26
# Dec is skipped for Daniel's own holiday, and Sat 9 Jan isn't made yet. In the fixtures those lessons carry
# credit written straight on, with no package behind it; the tests "with money" give Lisa a real package, a
# lesson paid by card with its hold, and a class place (with_money). Tom Lee is Chloe's father; Marcus Tan is
# from another family.
class StudentHolidaysApiTest < ActionDispatch::IntegrationTest
  HOLIDAYS = "/api/v1/student/holidays".freeze
  AWAY = { starts_on: "2026-12-19", ends_on: "2027-01-09" }.freeze

  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def statuses = %i[chloe_today chloe_dec_19 chloe_jan_2].map { lessons(_1).reload.status }
  def places = GroupClassPlace.where(learner: chloe).joins(:group_class).order("group_classes.starts_at").map(&:status)
  def credit_left = Credits.balance(payer_id: lisa.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current).minutes

  # Everything a holiday can change about lessons and money: cancellations, skipped weeks, each of Chloe's
  # lessons with the credit it reserves, credit batches with what is left in them, credit reserved or used,
  # card payments, class places, who was told, and the holidays.
  def booked
    [ Cancellation.order(:id).pluck(:lesson_id, :inside_window, :waived_minutes), SeriesWeek.order(:id).pluck(:id, :status, :reason),
      Lesson.where(learner: chloe).order(:id).pluck(:id, :status, :reserved_credit_minutes),
      CreditBatch.order(:id).map { [ _1.id, _1.minutes, _1.left_minutes ] }, credit_left,
      CreditUse.order(:id).pluck(:id, :lesson_id, :minutes, :status),
      CardPayment.order(:id).pluck(:id, :lesson_id, :status, :amount_cents, :charged_cents),
      GroupClassPlace.order(:id).pluck(:id, :status, :cancelled_at), Notification.order(:id).pluck(:id, :kind),
      StudentHoliday.order(:id).pluck(:id, :starts_on, :ends_on) ]
  end

  setup { travel_to t("2026-12-12 08:45") }

  # Real money behind Chloe's lessons, with payments on (Payments::Fake) for the block: a package of 3 h with
  # Daniel that pays for today, Sat 19 Dec and Sat 2 Jan (reserved by Credits::Settle, as booking does), a
  # lesson on Mon 14 Dec at 10:00 am paid by card with its hold placed (CardHoldsJob), and Chloe's place in
  # Daniel's weekly Wednesday 8:00 am class (16, 23 and 30 Dec, 6 Jan).
  def with_money
    give_credit(lisa, 180)
    %i[chloe_today chloe_dec_19 chloe_jan_2].each do |name|
      lessons(name).update_columns(reserved_credit_minutes: 0)
      Credits::Settle.new(lessons(name), now: Time.current).call
    end
    give_card(lisa)
    @card_lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }
    first = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    GroupClasses::Join.new(first, lisa, now: Time.current, child_names: [ "Chloe" ]).call
    with_payments do |fake|
      CardHoldsJob.perform_now
      assert_equal [ [ 60 ] * 3, 0, [ "held" ], %w[confirmed] * 4 ],
                   [ %i[chloe_today chloe_dec_19 chloe_jan_2].map { lessons(_1).reload.reserved_credit_minutes }, credit_left,
                     @card_lesson.card_payments.map(&:status), places ]
      yield fake
    end
  end

  # A GET sends its params in the address, as the app does; the others send JSON.
  def ask(verb, path, params, headers = {})
    send(verb, path, params: params, headers: headers, as: (:json unless verb == :get))
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239876")
  end

  def tom_headers
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # Lisa sets Chloe's holiday, Sat 19 Dec to Sat 9 Jan, as hicoach.app would.
  def lisa_sets_it
    StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 9), now: Time.current).call.sole
  end

  test "with no holiday, Lisa's screen has hicoach.app's words, the form and the earliest day" do
    get HOLIDAYS, headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Holidays", "Tell your coaches when you're away. Lessons in those dates are cancelled, no weekly lessons are made in them, " \
                               "and your weekly lessons carry on afterwards.", [] ], body.values_at("title", "intro", "holidays")
    assert_equal [ "No holidays set", "Away soon? Add the first and last day below, and you see what it changes before anything is set.", nil ],
                 body.values_at("none_line", "none_hint", "nobody_line")
    # Lisa has no lessons of her own, so Chloe is away without being picked.
    assert_equal({ "title" => "Add a holiday", "who_label" => "Who is away?", "ask_who" => false,
                   "people" => [ { "id" => chloe.id, "name" => "Chloe", "ticked" => true } ], "button" => "See what it changes" }, body["add"])
    assert_equal [ "2026-12-12", "https://hicoach.app/account/holidays" ], body.values_at("earliest_day", "web_url")
    assert_equal({ "first_day" => "First day away", "last_day" => "Last day away", "change" => "Change dates", "remove" => "Remove holiday" },
                 body["words"])
  end

  test "the example: the preview says what Chloe's holiday changes, and changes nothing" do
    assert_no_changes -> { booked } do
      get "#{HOLIDAYS}/preview", params: AWAY, headers: auth(:lisa)
    end
    assert_response :ok
    assert_matches_example "student_holiday_preview.json", body
    assert_equal [ "Holiday, Sat 19 Dec – Sat 9 Jan", "Away: Chloe.", nil, nil ], body.values_at("title", "away_line", "warning", "nothing_line")
    assert_equal [ [ "Sat 19 Dec, 11:00 am with Daniel, for Chloe", "Cancelled. Nothing is charged. Your 1 h of credit comes back.", false ],
                   [ "Sat 2 Jan, 11:00 am with Daniel, for Chloe", "Cancelled. Nothing is charged. Your 1 h of credit comes back.", false ],
                   [ "Sat 9 Jan, 11:00 am with Daniel, for Chloe", "No lesson that week.", false ] ],
                 body["lines"].map { _1.values_at("title", "detail", "charged") }
    assert_equal [ [ "Chloe's weekly lesson with Daniel starts again on Sat 16 Jan." ], "Daniel is told.", "Set holiday", "Go back" ],
                 body.values_at("resume_lines", "told_line", "button", "back_label")
    assert_equal [ "2026-12-19", "2027-01-09", [ chloe.id ] ], body.values_at("starts_on", "ends_on", "learner_ids")
  end

  test "Lisa sets it: the lessons are cancelled, and the answer has the notice and the screen; sent again, it answers as set and nothing changes" do
    post HOLIDAYS, params: AWAY, headers: auth(:lisa), as: :json
    assert_response :created
    assert_equal "Your holiday, Sat 19 Dec – Sat 9 Jan, is set. Daniel has been told.", body["notice"]
    assert_matches_example "student_holidays.json", body["screen"]
    holiday = StudentHoliday.sole
    assert_equal [ { "id" => holiday.id, "dates" => "Sat 19 Dec – Sat 9 Jan", "who" => "Chloe", "set_by_line" => nil, "starts_on" => "2026-12-19",
                     "ends_on" => "2027-01-09", "first_day_stays" => false, "may_change" => true } ], body.dig("screen", "holidays")
    assert_equal [ nil, nil ], body["screen"].values_at("none_line", "none_hint")
    assert_equal %w[confirmed cancelled cancelled], statuses
    assert_equal 1, Notification.where(kind: "student_holiday_set", user: users(:daniel)).count

    assert_same_when_sent_again(except: %w[notice])
    assert_equal "Your holiday, Sat 19 Dec – Sat 9 Jan, is set.", body["notice"]
    # Other days, or the same days from Chloe's other parent, are another holiday.
    post HOLIDAYS, params: AWAY.merge(ends_on: "2027-01-08"), headers: auth(:lisa), as: :json
    assert_equal [ "holiday_overlaps", "Chloe already has a holiday in those dates." ], error
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: %w[parent], password: "correct-horse")
    GuardianLink.create!(parent: tom, learner: learners(:chloe), invited_by: users(:lisa))
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    post HOLIDAYS, params: AWAY, headers: bearer(body.fetch("token")), as: :json
    assert_equal [ "holiday_overlaps", "Chloe already has a holiday in those dates." ], error
  end

  test "a holiday from today: the preview says the late lesson's credit is used" do
    get "#{HOLIDAYS}/preview", params: { starts_on: "2026-12-12", ends_on: "2026-12-13" }, headers: auth(:lisa)
    assert_equal [ [ "Sat 12 Dec, 11:00 am with Daniel, for Chloe",
                     "Cancelled. It's less than 24 hours before the lesson, so your 1 h of credit for the lesson is used and doesn't come back.", true ] ],
                 body["lines"].map { _1.values_at("title", "detail", "charged") }
  end

  test "with money: setting uses the late lesson's credit, lets the card hold go and gives up the class place; sent again, none of it happens twice" do
    with_money do |fake|
      dates = { starts_on: "2026-12-12", ends_on: "2026-12-16" }
      post HOLIDAYS, params: dates, headers: auth(:lisa), as: :json
      assert_response :created
      CardHoldsJob.perform_now
      today = lessons(:chloe_today).reload
      assert_equal [ "cancelled", true, 60, %w[used] ], [ today.status, today.cancellation.charged?, today.reserved_credit_minutes, today.credit_uses.map(&:status) ]
      assert_equal [ "cancelled", false, %w[released] ], [ @card_lesson.reload.status, @card_lesson.cancellation.charged?, @card_lesson.card_payments.map(&:status) ]
      assert_equal [ %w[cancelled confirmed confirmed confirmed], 0, [ "skipped" ] ],
                   [ places, credit_left, SeriesWeek.where(reason: "student_holiday").map(&:status) ]
      released = fake.released.size

      assert_no_changes -> { booked } do
        assert_same_when_sent_again(except: %w[notice])
        CardHoldsJob.perform_now
      end
      assert_equal released, fake.released.size
    end
  end

  test "with money: changing the dates gives the days removed back their credit and class places; sent twice, the second changes nothing" do
    with_money do |fake|
      post HOLIDAYS, params: AWAY, headers: auth(:lisa), as: :json
      CardHoldsJob.perform_now
      holiday = StudentHoliday.sole
      assert_equal [ %w[confirmed cancelled cancelled], %w[confirmed cancelled cancelled cancelled] ], [ statuses, places ]

      patch "#{HOLIDAYS}/#{holiday.id}", params: { starts_on: "2026-12-19", ends_on: "2026-12-26" }, headers: auth(:lisa), as: :json
      assert_response :ok
      CardHoldsJob.perform_now
      assert_equal [ %w[confirmed cancelled confirmed], %w[confirmed cancelled confirmed confirmed] ], [ statuses, places ]
      after_change = booked
      released = fake.released.size

      assert_no_changes -> { booked } do
        patch "#{HOLIDAYS}/#{holiday.id}", params: { starts_on: "2026-12-19", ends_on: "2026-12-26" }, headers: auth(:lisa), as: :json
        assert_response :ok
        CardHoldsJob.perform_now
      end
      assert_equal "The holiday is now Sat 19 – Sat 26 Dec.", body["notice"]
      assert_equal [ after_change, released ], [ booked, fake.released.size ]
    end
  end

  test "with money: a change goes by the dates Lisa read: changed by Tom since, no lesson, credit or card moves; read again, it does what the question says" do
    with_money do |fake|
      post HOLIDAYS, params: AWAY, headers: auth(:lisa), as: :json
      CardHoldsJob.perform_now
      holiday = StudentHoliday.sole
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)
      # From today: today's lesson is a late cancellation. Read from Sat 19 Dec - Sat 9 Jan, the later weeks come back too.
      longer = { starts_on: "2026-12-12", ends_on: "2026-12-26" }
      read = lambda do
        get "#{HOLIDAYS}/#{holiday.id}/change_preview", params: longer, headers: auth(:lisa)
        [ body.slice("seen_starts_on", "seen_ends_on"), body["lines"].map { _1.values_at("title", "charged") } ]
      end
      seen, lines = read.call
      assert_includes lines, [ "Sat 12 Dec, 11:00 am with Daniel, for Chloe", true ]
      assert_includes lines, [ "Sat 2 Jan, 11:00 am with Daniel, for Chloe", false ]

      patch "#{HOLIDAYS}/#{holiday.id}", params: { starts_on: "2026-12-19", ends_on: "2027-01-02" }, headers: tom_headers, as: :json
      assert_response :ok
      CardHoldsJob.perform_now
      released = fake.released.size
      assert_no_changes -> { booked } do
        patch "#{HOLIDAYS}/#{holiday.id}", params: longer.merge(seen), headers: auth(:lisa), as: :json
        assert_equal "holiday_changed", error.first
        delete "#{HOLIDAYS}/#{holiday.id}", params: seen, headers: auth(:lisa), as: :json
        assert_equal "holiday_changed", error.first
        CardHoldsJob.perform_now
      end
      assert_equal released, fake.released.size
      assert_equal %w[confirmed cancelled cancelled], statuses

      seen, lines = read.call
      assert_equal %w[2026-12-19 2027-01-02], seen.values
      assert_includes lines, [ "Sat 12 Dec, 11:00 am with Daniel, for Chloe", true ]
      patch "#{HOLIDAYS}/#{holiday.id}", params: longer.merge(seen), headers: auth(:lisa), as: :json
      assert_response :ok
      assert_equal [ %w[cancelled cancelled confirmed], %w[used] ], [ statuses, lessons(:chloe_today).reload.credit_uses.map(&:status) ]
    end
  end

  test "with money: removing gives every week back its credit and class place; sent again, it is not found and nothing changes" do
    with_money do |fake|
      post HOLIDAYS, params: AWAY, headers: auth(:lisa), as: :json
      CardHoldsJob.perform_now
      holiday = StudentHoliday.sole
      delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
      assert_response :ok
      CardHoldsJob.perform_now
      assert_equal [ %w[confirmed confirmed confirmed], %w[confirmed confirmed confirmed confirmed] ], [ statuses, places ]
      released = fake.released.size

      assert_no_changes -> { booked } do
        delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
        assert_response :not_found
        CardHoldsJob.perform_now
      end
      assert_equal released, fake.released.size
    end
  end

  test "a remove or change that loses the race to the same remove answers not found" do
    holiday = lisa_sets_it
    found_before = StudentHoliday.find(holiday.id)
    delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    assert_response :ok
    # The second request found the holiday before the first removed it.
    StudentHolidays.stub(:find, found_before) do
      assert_no_changes -> { booked } do
        [ [ :delete, {} ], [ :patch, { starts_on: "2026-12-19", ends_on: "2026-12-26" } ] ].each do |verb, params|
          ask(verb, "#{HOLIDAYS}/#{holiday.id}", params, auth(:lisa))
          assert_response :not_found
          assert_equal [ "not_found", "That holiday isn't on your list any more." ], error
        end
      end
    end
  end

  test "changing the dates: the preview says what comes back; sent twice, the second changes no lesson" do
    holiday = lisa_sets_it
    shorter = { starts_on: "2026-12-19", ends_on: "2026-12-26" }
    assert_no_changes -> { booked } do
      get "#{HOLIDAYS}/#{holiday.id}/change_preview", params: shorter, headers: auth(:lisa)
    end
    assert_response :ok
    assert_matches_example "student_holiday_change_preview.json", body
    assert_equal [ holiday.id, "Change Chloe's holiday?", [ "From Sat 19 Dec – Sat 9 Jan to Sat 19 – Sat 26 Dec." ] ],
                 body.values_at("id", "title", "intro_lines")
    assert_equal [ [ "Sat 2 Jan, 11:00 am with Daniel, for Chloe", "Back on." ], [ "Sat 9 Jan, 11:00 am with Daniel, for Chloe", "Back on." ] ],
                 body["lines"].map { _1.values_at("title", "detail") }
    assert_equal [ "Daniel is told.", "Change dates", false, "Keep the holiday as it is", "2026-12-19", "2026-12-26" ],
                 body.values_at("told_line", "button", "removing", "keep_label", "starts_on", "ends_on")

    patch "#{HOLIDAYS}/#{holiday.id}", params: shorter, headers: auth(:lisa), as: :json
    assert_response :ok
    assert_equal "The holiday is now Sat 19 – Sat 26 Dec. 2 weekly lessons are back on. Daniel has been told.", body["notice"]
    assert_equal [ "Sat 19 – Sat 26 Dec" ], body.dig("screen", "holidays").pluck("dates")
    assert_equal %w[confirmed cancelled confirmed], statuses

    assert_no_changes -> { booked } do
      patch "#{HOLIDAYS}/#{holiday.id}", params: shorter, headers: auth(:lisa), as: :json
    end
    assert_response :ok
    assert_equal "The holiday is now Sat 19 – Sat 26 Dec.", body["notice"]
  end

  test "the dates changed by the other parent since the preview: nothing is done, and the refusal says the dates now" do
    holiday = lisa_sets_it
    get "#{HOLIDAYS}/#{holiday.id}/change_preview", headers: auth(:lisa)
    seen = body.slice("seen_starts_on", "seen_ends_on")
    assert_equal %w[2026-12-19 2027-01-09], seen.values
    shorter = { starts_on: "2026-12-19", ends_on: "2026-12-26" }
    patch "#{HOLIDAYS}/#{holiday.id}", params: shorter.merge(seen), headers: auth(:lisa), as: :json
    assert_response :ok

    assert_no_changes -> { booked } do
      # The same change again, its answer lost, is no change by somebody.
      patch "#{HOLIDAYS}/#{holiday.id}", params: shorter.merge(seen), headers: auth(:lisa), as: :json
      assert_response :ok
      delete "#{HOLIDAYS}/#{holiday.id}", params: seen, headers: auth(:lisa), as: :json
    end
    assert_response :conflict
    assert_equal [ "holiday_changed", "Nothing was done: somebody changed this, after you opened it. The dates now: Sat 19 – Sat 26 Dec." ], error
  end

  test "removing: the preview asks first, the lessons come back, and sent again it is not found" do
    holiday = lisa_sets_it
    get "#{HOLIDAYS}/#{holiday.id}/change_preview", headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Remove Chloe's holiday?", [ "Sat 19 Dec – Sat 9 Jan." ], "Remove holiday", true, nil, nil ],
                 body.values_at("title", "intro_lines", "button", "removing", "starts_on", "ends_on")
    assert_equal [ "Back on." ] * 3, body["lines"].pluck("detail")
    assert_equal %w[confirmed cancelled cancelled], statuses

    delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    assert_response :ok
    assert_equal "The holiday is removed. 3 weekly lessons are back on. Daniel has been told.", body["notice"]
    assert_equal [ [], "No holidays set" ], body["screen"].values_at("holidays", "none_line")
    assert_equal %w[confirmed confirmed confirmed], statuses

    assert_no_changes -> { booked } do
      delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    end
    assert_response :not_found
    assert_equal [ "not_found", "That holiday isn't on your list any more." ], error
  end

  test "a holiday that has started ends yesterday when removed; removed again, it is gone, as one that hadn't started" do
    holiday = StudentHoliday.create!(learner: chloe, starts_on: Date.new(2026, 12, 10), ends_on: Date.new(2026, 12, 20), set_by: lisa)
    get HOLIDAYS, headers: auth(:lisa)
    assert_equal [ true ], body["holidays"].pluck("first_day_stays")
    delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    assert_response :ok
    assert_equal "The holiday has ended.", body["notice"]
    assert_equal Date.new(2026, 12, 11), holiday.reload.ends_on

    # The app then says that it is removed when it sent the removal itself; the other parent never reads who did it.
    [ %w[delete], %w[get change_preview] ].each do |verb, page|
      assert_no_changes -> { booked } do
        send(verb, [ HOLIDAYS, holiday.id, page ].compact.join("/"), headers: auth(:lisa))
      end
      assert_response :not_found
      assert_equal [ "not_found", "That holiday isn't on your list any more." ], error
    end
    travel_to(t("2026-12-13 00:10")) { delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa) }
    assert_response :not_found
    assert_equal Date.new(2026, 12, 11), holiday.reload.ends_on
  end

  test "a holiday that ended by itself is over, and removing it says so" do
    holiday = StudentHoliday.create!(learner: chloe, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 20), set_by: lisa)
    travel_to(t("2026-12-21 09:00")) { delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa) }
    assert_response :conflict
    assert_equal [ "holiday_over", "That holiday is over, so there is nothing to change." ], error
  end

  test "refusals answer with the code and hicoach.app's sentence, and change nothing" do
    headers = auth(:lisa)
    own = Learner.create!(user: lisa, name: lisa.name)
    date = "Pick a first and last day that are today or later, with the last day not before the first."
    [ [ { starts_on: "2026-12-01", ends_on: "2026-12-19" }, 422, "invalid_date", date ],
      [ { starts_on: "2026-12-20", ends_on: "2026-12-19" }, 422, "invalid_date", date ],
      [ { starts_on: "", ends_on: "" }, 422, "invalid_date", date ],
      [ {}, 422, "invalid_date", date ],
      [ { starts_on: "next week", ends_on: [ "2026-12-19" ] }, 422, "invalid_date", date ],
      [ AWAY.merge(learner_ids: []), 409, "holiday_nobody", "Tick who is away." ] ].each do |params, status, *refusal|
      %i[get post].each do |verb|
        assert_no_changes -> { booked } do
          ask(verb, verb == :get ? "#{HOLIDAYS}/preview" : HOLIDAYS, { learner_ids: [ own.id ] }.merge(params), headers)
        end
        assert_response status, "#{verb} #{params}"
        assert_equal refusal, error
      end
    end

    holiday = lisa_sets_it
    get "#{HOLIDAYS}/#{holiday.id}/change_preview", params: { starts_on: "2026-12-19", ends_on: "2026-12-18" }, headers: headers
    assert_equal [ 422, "invalid_date" ], [ response.status, body.dig("error", "code") ]
    patch "#{HOLIDAYS}/#{holiday.id}", params: { starts_on: "2026-12-19" }, headers: headers, as: :json
    assert_equal [ 422, "invalid_date" ], [ response.status, body.dig("error", "code") ]
    assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 9) ], [ holiday.reload.starts_on, holiday.ends_on ]
  end

  test "a holiday of more than a month has no maximum: the preview warns, in case the dates were a slip" do
    get "#{HOLIDAYS}/preview", params: { starts_on: "2026-12-19", ends_on: "2027-03-18" }, headers: auth(:lisa)
    assert_response :ok
    assert_equal "This holiday is 3 months long. Is that right?", body["warning"]
  end

  test "Lisa with lessons of her own picks who is away" do
    own = Learner.create!(user: lisa, name: lisa.name)
    get HOLIDAYS, headers: auth(:lisa)
    assert_equal [ true, [ [ own.id, "Me" ], [ chloe.id, "Chloe" ] ] ], [ body.dig("add", "ask_who"), body.dig("add", "people").map { _1.values_at("id", "name") } ]
    get "#{HOLIDAYS}/preview", params: AWAY.merge(learner_ids: [ own.id, chloe.id ]), headers: auth(:lisa)
    assert_equal "Away: you and Chloe.", body["away_line"]
    post HOLIDAYS, params: AWAY.merge(learner_ids: [ chloe.id ]), headers: auth(:lisa), as: :json
    assert_response :created
    assert_equal [ chloe ], StudentHoliday.all.map(&:learner)
  end

  test "Tom, Chloe's second parent, changes the holiday Lisa set and sets one of his own for Chloe" do
    holiday = lisa_sets_it
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)
    headers = tom_headers
    get HOLIDAYS, headers: headers
    assert_equal [ [ holiday.id, "Chloe", "Set by Lisa Moh." ] ], body["holidays"].map { _1.values_at("id", "who", "set_by_line") }
    patch "#{HOLIDAYS}/#{holiday.id}", params: { starts_on: "2026-12-19", ends_on: "2026-12-26" }, headers: headers, as: :json
    assert_response :ok
    assert_equal %w[confirmed cancelled confirmed], statuses
    # Lisa pays for the lessons that came back, so she is told.
    assert Notification.exists?(kind: "student_holiday_changed", user: lisa)

    post HOLIDAYS, params: { starts_on: "2027-01-30", ends_on: "2027-01-31" }, headers: headers, as: :json
    assert_response :created
    assert_equal [ tom ], StudentHoliday.where(starts_on: Date.new(2027, 1, 30)).map(&:set_by)
  end

  test "a holiday Daniel set for Chloe: Lisa sees who set it and can remove it, and Daniel is told" do
    holiday = StudentHolidays::Set.new(users(:daniel), learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 9),
                                       now: Time.current, coach: coach_profiles(:daniel)).call.sole
    get HOLIDAYS, headers: auth(:lisa)
    assert_equal [ [ "Set by Daniel Reyes, for lessons with Daniel only.", true ] ], body["holidays"].map { _1.values_at("set_by_line", "may_change") }
    delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    assert_response :ok
    assert_not StudentHoliday.exists?(holiday.id)
    assert_equal [ users(:daniel) ], Notification.where(kind: "student_holiday_removed").map(&:user)
  end

  test "another family's child or holiday is not found, signed out is 401, and a coach with no student side has nobody to set one for" do
    holiday = lisa_sets_it
    paths = [ [ :get, "#{HOLIDAYS}/#{holiday.id}/change_preview" ], [ :patch, "#{HOLIDAYS}/#{holiday.id}" ], [ :delete, "#{HOLIDAYS}/#{holiday.id}" ] ]
    [ [ :get, HOLIDAYS ], [ :get, "#{HOLIDAYS}/preview" ], [ :post, HOLIDAYS ], *paths ].each do |verb, path|
      ask(verb, path, AWAY)
      assert_response :unauthorized, path
    end

    %i[marcus daniel].each do |who|
      headers = auth(who)
      get HOLIDAYS, headers: headers
      assert_equal [], body["holidays"], who
      assert_no_changes -> { booked } do
        paths.each do |verb, path|
          ask(verb, path, { starts_on: "2026-12-19", ends_on: "2026-12-20" }, headers)
          assert_response :not_found, "#{who} #{path}"
          assert_equal [ "not_found", "That holiday isn't on your list any more." ], error
        end
        [ [ :get, "#{HOLIDAYS}/preview" ], [ :post, HOLIDAYS ] ].each do |verb, path|
          ask(verb, path, { starts_on: "2027-01-30", ends_on: "2027-01-31", learner_ids: [ chloe.id ] }, headers)
          assert_response :not_found, "#{who} #{path}"
          assert_equal [ "not_found", "That child isn't on your list." ], error
        end
      end
    end

    get HOLIDAYS, headers: auth(:daniel)
    assert_equal [ nil, "A holiday is for lessons you have booked. Book a lesson first.", nil ], body.values_at("none_hint", "nobody_line", "add")
    post HOLIDAYS, params: { starts_on: "2027-01-30", ends_on: "2027-01-31" }, headers: auth(:daniel), as: :json
    assert_equal [ 409, "holiday_nobody" ], [ response.status, body.dig("error", "code") ]
    delete "#{HOLIDAYS}/nonsense", headers: auth(:lisa)
    assert_response :not_found
  end

  test "a switched-off account's token opens nothing" do
    headers = auth(:lisa)
    lisa.update_columns(switched_off_at: Time.current)
    get HOLIDAYS, headers: headers
    assert_response :unauthorized
    assert_equal "account_switched_off", body.dig("error", "code")
    assert_no_difference("StudentHoliday.count") { post HOLIDAYS, params: AWAY, headers: headers, as: :json }
    assert_response :unauthorized
  end

  test "a child taken off the list on another device as their holiday is set is not found, and nothing is set" do
    ethan = Children.add(lisa, name: "Ethan", birth_year: "2019", now: Time.current)
    headers = auth(:lisa)
    sets = StudentHolidays::Set.method(:new)
    removed_first = lambda do |*args, **options|
      sets.call(*args, **options).tap { Children.remove(lisa, Learner.find(ethan.id)) }
    end
    StudentHolidays::Set.stub(:new, removed_first) do
      post HOLIDAYS, params: { starts_on: "2026-12-19", ends_on: "2026-12-20", learner_ids: [ ethan.id ] }, headers: headers, as: :json
    end
    assert_response :not_found
    assert_equal [ "not_found", "That child isn't on your list." ], error
    assert_empty StudentHoliday.where(starts_on: Date.new(2026, 12, 19))
  end
end
