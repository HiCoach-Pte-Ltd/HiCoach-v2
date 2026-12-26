require "test_helper"

# A student asks to move a lesson in a browser, hicoach.app/home/lessons/<id>/move, and can take
# the request back (spec, "Student side, 8 Dec 2026"). Lisa pays for Chloe's Sat 19 Dec 11:00 am
# lesson with Daniel; it is Sat 12 Dec 2026, 8:45 am.
class WebLessonMovePagesTest < ActionDispatch::IntegrationTest
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)
  def lesson = lessons(:chloe_dec_19)
  def page = "/home/lessons/#{lesson.id}"

  def sign_in_as_lisa
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  test "a booked lesson's page offers to move it" do
    at_sample_time do
      sign_in_as_lisa
      get page
      assert_includes response.body, %(href="#{page}/move">Move lesson)
    end
  end

  test "the move page lists Daniel's free times to tick" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "this_lesson" }
      assert_response :ok
      assert_includes response.body, "Move Sat 19 Dec, 11:00 am"
      assert_includes response.body, "Pick one or more times that suit you. Daniel accepts one of them, or declines."
      assert_includes response.body, "Until Daniel accepts, the lesson stays on Sat 19 Dec, 11:00 am. Moving a lesson is free."
      assert_includes response.body, %(type="checkbox" name="times[]" value="2026-12-13T09:00:00+08:00")
      assert_includes response.body, %(value="2026-12-16T07:00:00+08:00")
      # Priya's lesson, and Daniel's holiday.
      assert_not_includes response.body, %(value="2026-12-13T08:00:00+08:00")
      assert_not_includes response.body, %(value="2026-12-25)
      assert_includes response.body, "Note for Daniel (optional)"
      assert_includes response.body, "Ask Daniel"
      # A day to a section, the first three open and the rest behind one button; one primary button,
      # then the quiet way back.
      assert_select "form > .web-days > fieldset.web-day", 3
      assert_select "details.web-more-days summary .web-more-shut", /\AShow \d+ more days\z/
      assert_select "details.web-more-days fieldset.web-day legend", minimum: 1
      assert_select ".web-detail button[type=submit]", 1
      assert_select "a.web-keep[href=?]", page, "Keep the lesson as it is"
    end
  end

  test "with travel time, only times that leave the gap are offered and taken; the coach's own picker still has them" do
    coach.update!(travel_minutes: 15)
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "this_lesson" }
      # 9:00 am on Sun 13 Dec is between Priya's lesson and Alex's.
      assert_not_includes response.body, %(value="2026-12-13T09:00:00+08:00")
      assert_includes response.body, %(value="2026-12-16T07:00:00+08:00")
      # The hour before the lesson itself is fine: moving it frees its time.
      assert_includes response.body, %(value="2026-12-19T10:00:00+08:00")

      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      assert_redirected_to "#{page}/move"
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end
    assert Coach::RescheduleOptions.offered?(coach, lesson, t("2026-12-13 09:00"), now: t("2026-12-12 08:45"))
  end

  test "a coach who takes one time shows round buttons, and says so" do
    coach.update!(reschedule_times_limit: 1)
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "this_lesson" }
      assert_includes response.body, "Pick a time that suits you. Daniel accepts it, or declines."
      assert_includes response.body, %(type="radio" name="times[]")
    end
  end

  test "a note with a NUL character is kept without it, and a note that isn't text is no note" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ], note: "School\u0000 concert" }
      assert_redirected_to page
      assert_equal "School concert", RescheduleRequest.find_by!(lesson: lesson).student_note_for_coach
    end
    RescheduleRequest.where(lesson: lesson).destroy_all
    at_sample_time do
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ], note: { "a" => "b" } }
      assert_redirected_to page
      assert_nil RescheduleRequest.find_by!(lesson: lesson).student_note_for_coach
    end
  end

  test "sending the request: Daniel has it, and the lesson's page shows it with Take back request" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00", "2026-12-16T07:00:00+08:00" ], note: "School concert" }
      assert_redirected_to page
      follow_redirect!
      request = RescheduleRequest.find_by!(lesson: lesson, requested_by: users(:lisa))
      assert_equal [ "waiting", "School concert", 2 ], [ request.status, request.student_note_for_coach, request.times.size ]
      assert_includes response.body, "Daniel has your request. Until Daniel accepts, the lesson stays on Sat 19 Dec, 11:00 am."
      assert_includes response.body, "You asked to move this lesson"
      assert_includes response.body, "The times you offered: Sun 13 Dec, 9:00 am; Wed 16 Dec, 7:00 am."
      assert_includes response.body, %(action="#{page}/requests/#{request.id}/take_back")
      assert_not_includes response.body, "Move lesson"

      get "#{page}/move"
      assert_redirected_to page
    end
  end

  test "the lesson was moved since the page was opened: nothing is asked, and the page opens again with the new day" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "this_lesson" }
      shown = css_select("input[name=shown]").sole["value"]
      lesson.update!(starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
      post "#{page}/move", params: { times: [ "2026-12-21T09:00:00+08:00" ], scope: "this_lesson", note: "School concert", shown: shown }
      assert_redirected_to "#{page}/move?scope=this_lesson"
      follow_redirect!
      assert_includes response.body, "This lesson was moved to Sun 20 Dec, 9:00 am, so your request isn&#39;t sent yet. Check it and press again."
      assert_includes response.body, "Move Sun 20 Dec, 9:00 am"
      assert_includes response.body, "School concert"
      assert_not RescheduleRequest.exists?(lesson: lesson)
    end
  end

  test "taking the request back" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      request = RescheduleRequest.find_by!(lesson: lesson, requested_by: users(:lisa))
      post "#{page}/requests/#{request.id}/take_back"
      assert_redirected_to page
      follow_redirect!
      assert_equal "withdrawn", request.reload.status
      assert_includes response.body, "Your request is taken back. The lesson stays on Sat 19 Dec, 11:00 am."
      assert_includes response.body, "Move lesson"

      # A second tap: the same answer, and no red box.
      post "#{page}/requests/#{request.id}/take_back"
      follow_redirect!
      assert_includes response.body, "Your request is taken back."
      assert_select ".web-error", 0
    end
  end

  test "sending the same request twice: one request, Daniel told once, and the same answer" do
    at_sample_time do
      sign_in_as_lisa
      2.times { post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] } }
      follow_redirect!
      assert_includes response.body, "Daniel has your request."
      assert_select ".web-error", 0
      assert_equal 1, RescheduleRequest.where(lesson: lesson).count
      assert_equal 1, Notification.where(kind: "reschedule_requested", lesson: lesson).count

      post "#{page}/move", params: { times: [ "2026-12-16T07:00:00+08:00" ] }
      follow_redirect!
      assert_select ".web-error", "A reschedule is already waiting for an answer on this lesson."
    end
  end

  test "the free times near the lesson come first: suggestions, then the days around it, with the rest behind buttons" do
    lesson.update!(starts_at: t("2027-01-08 10:00"), ends_at: t("2027-01-08 11:00"))
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "this_lesson" }
      assert_select "form > fieldset.web-day:first-of-type legend", "Suggested"
      suggested = css_select("form > fieldset.web-day input").map { _1["value"] }
      offered = css_select(".web-days input").map { _1["value"] }
      assert_operator suggested.size, :>=, 4
      assert_empty suggested - offered, "every suggestion can be picked on its day too"
      assert_equal "2027-01-09T10:00:00+08:00", suggested.first, "the same time a day later"
      open_days = css_select("form > .web-days > fieldset.web-day legend").map(&:text)
      assert_equal [ "Thu 7 Jan", "Sat 9 Jan", "Sun 10 Jan" ], open_days, "Daniel doesn't teach on Fridays"
      assert_select "details .web-more-shut", /\AShow \d+ earlier days\z/
    end
  end

  test "a change to the weekly lesson has no suggestions" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "all_later" }
      assert_select "legend", text: "Suggested", count: 0
    end
  end

  test "no time picked says so and keeps the note; when one time has gone the others stay picked" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { scope: "this_lesson", note: "Any day after camp" }
      assert_redirected_to "#{page}/move?scope=this_lesson"
      follow_redirect!
      assert_select ".web-error", "Pick a time first."
      assert_select "textarea[name=note]", "Any day after camp"

      # Priya has Sun 13 Dec, 8:00 am. The other day is behind the button, which is then open.
      far = css_select("details.web-more-days input").last["value"]
      post "#{page}/move", params: { scope: "this_lesson", note: "Any day after camp", times: [ "2026-12-13T08:00:00+08:00", far ] }
      follow_redirect!
      assert_select ".web-error", "That time isn't free any more. Pick another time."
      assert_equal [ far ], css_select("input[checked]").map { _1["value"] }
      assert_select "details[open] input[checked]", 1
      assert_select "textarea[name=note]", "Any day after camp"
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end
  end

  test "pressed on the page as it is: the request is for what the page says is moved, and not for one lesson" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "until", until_on: "2027-01-02" }
      fields = css_select("form.web-sheet input[type=hidden][name]").to_h { [ _1["name"], _1["value"] ] }
      post "#{page}/move", params: fields.merge("times" => [ "2026-12-20T09:00:00+08:00" ])
      asked = RescheduleRequest.where(lesson: lesson, requested_by: users(:lisa)).pluck(:scope, :until_on)
      assert_equal [ [ "until", Date.new(2027, 1, 2) ] ], asked
    end
  end

  test "a suggested time that stays picked is ticked once, not again on its day" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "this_lesson" }
      suggested = css_select("fieldset.web-day").find { _1.at_css("legend").text.squish == "Suggested" }.at_css("input")["value"]
      post "#{page}/move", params: { scope: "this_lesson", times: [ suggested, "2026-12-13T08:00:00+08:00" ] }
      follow_redirect!
      assert_equal [ suggested ], css_select("input[name='times[]'][checked]").map { _1["value"] }
    end
  end

  test "Daniel answered while the page was open: the request can't be taken back, and the lesson's page says why" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      request = RescheduleRequest.find_by!(lesson: lesson)
      Reschedules::Answer.new(request, by: users(:daniel), accept: true, now: Time.current).call
      post "#{page}/requests/#{request.id}/take_back"
      follow_redirect!
      assert_select ".web-error[role=alert]"
      assert_equal [ "accepted", t("2026-12-13 09:00") ], [ request.reload.status, lesson.reload.starts_at ]
    end
  end

  test "a word HiCoach doesn't allow, or more times than Daniel takes, goes back to the picker with the times and the note" do
    coach.update!(reschedule_times_limit: 2)
    words, ENV["BLOCKED_WORDS"] = ENV["BLOCKED_WORDS"], "rascal"
    times = %w[2026-12-13T09:00:00+08:00 2026-12-16T07:00:00+08:00 2026-12-16T08:00:00+08:00]
    at_sample_time do
      sign_in_as_lisa
      [ [ times.first(2), "Move it, you rascal." ], [ times, "Morning is best." ] ].each do |picked, note|
        post "#{page}/move", params: { times: picked, note: note, scope: "this_lesson" }
        assert_equal 0, RescheduleRequest.where(lesson: lesson).count
        follow_redirect!
        assert_select ".web-error[role=alert]"
        assert_select "textarea[name=note]", text: note
        assert_equal picked, css_select("input[name='times[]'][checked]").map { _1["value"] }.uniq.sort
      end
    end
  ensure
    ENV["BLOCKED_WORDS"] = words
  end

  test "a time ticked among the suggestions and on its day is one time" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00", "2026-12-13T09:00:00+08:00" ] }
      assert_redirected_to page
      assert_equal 1, RescheduleRequest.find_by!(lesson: lesson).times.size
    end
  end

  test "a time that isn't free, or can't be read, goes back to the move page with the reason" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T08:00:00+08:00" ] }
      assert_redirected_to "#{page}/move"
      follow_redirect!
      assert_includes response.body, "That time isn&#39;t free any more. Pick another time."
      post "#{page}/move", params: { times: [ "not a time" ] }
      assert_redirected_to "#{page}/move"
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end
  end

  test "a coach who takes no requests: no Move lesson, and the page says why" do
    coach.update!(reschedule_times_limit: 0)
    at_sample_time do
      sign_in_as_lisa
      get page
      assert_not_includes response.body, "Move lesson"
      assert_includes response.body, "Daniel doesn&#39;t take requests to move a lesson. Message Daniel, or cancel the lesson."
      get "#{page}/move"
      assert_redirected_to page
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      assert_redirected_to page
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end
  end

  test "a weekly lesson first asks what to move, then for a period until when" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move"
      assert_response :ok
      assert_includes response.body, "What do you want to move?"
      assert_select "a.web-choice-row[href=?] .web-row-name", "#{page}/move?scope=this_lesson", "This lesson only"
      assert_select "a.web-choice-row[href=?] .web-row-name", "#{page}/move?scope=until", "Until a date"
      assert_select "a.web-choice-row[href=?] .web-row-name", "#{page}/move?scope=all_later", "This and all future lessons"
      assert_includes response.body, "The weekly lesson stays on Saturdays at 11:00 am."
      assert_not_includes response.body, "Ask Daniel"

      get "#{page}/move", params: { scope: "until" }
      assert_includes response.body, "Until when?"
      assert_includes response.body, "The lessons from Sat 19 Dec to the date you pick move. After it they go back to Saturdays at 11:00 am."
      # Daniel's holiday skipped Sat 26 Dec.
      assert_not_includes response.body, %(<option value="2026-12-26">)
      assert_includes response.body, %(<option value="2027-01-02">Sat 2 Jan</option>)
      # A date that isn't one of the series' weeks asks again.
      get "#{page}/move", params: { scope: "until", until_on: "2027-01-03" }
      assert_includes response.body, "Until when?"
    end
  end

  test "Daniel has no free time as far as the picker goes: the page says until when it looked, with a way to write to him" do
    CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2027, 1, 31), set_at: t("2026-12-12 08:00"))
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "this_lesson" }
      # 14 Jan is the last day that can be picked.
      assert_select "p", "Daniel has no free times before Fri 15 Jan. Message Daniel to find a time."
      assert_select "a.web-button[href='/chat/daniel-reyes']", "Message Daniel"
      assert_select "a.web-keep[href=?]", page
    end
  end

  test "a one-off lesson goes straight to the times" do
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      one_off = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-18 07:00"), ends_at: t("2026-12-18 08:00"))
      get "/home/lessons/#{one_off.id}/move", params: { scope: "all_later" }
      assert_response :ok
      assert_includes response.body, "Move Fri 18 Dec, 7:00 am"
      assert_includes response.body, %(type="checkbox" name="times[]")
    end
  end

  test "moving this and all future lessons: one time to pick, naming the weeks it leaves out" do
    at_sample_time do
      # Someone else has Sun 3 Jan 9:00 am, so that week has no lesson at the new time.
      create_confirmed(learner: :alex, starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"))
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "all_later" }
      assert_response :ok
      assert_includes response.body, "Move every lesson from Sat 19 Dec"
      assert_includes response.body, "Pick the new time for Sat 19 Dec&#39;s lesson: the later ones move with it. Daniel accepts it, or declines."
      assert_includes response.body, "Until Daniel accepts, the lessons stay on Saturdays at 11:00 am. Moving a lesson is free."
      assert_includes response.body, %(type="radio" name="times[]" value="2026-12-20T09:00:00+08:00")
      assert_match(/No lesson on (Sun 27 Dec and )?Sun 3 Jan: Daniel isn&#39;t free then\./, response.body)
      # Only the days within 6 days of the usual one.
      assert_not_includes response.body, %(value="2026-12-27)

      post "#{page}/move", params: { scope: "all_later", times: [ "2026-12-20T09:00:00+08:00" ] }
      assert_redirected_to page
      follow_redirect!
      request = RescheduleRequest.find_by!(lesson: lesson, requested_by: users(:lisa))
      assert_equal [ "all_later", "waiting", t("2026-12-20 09:00") ], [ request.scope, request.status, request.new_starts_at ]
      assert_includes request.reschedule_request_weeks.map { [ _1.usual_starts_at, _1.choice ] }, [ t("2027-01-02 11:00"), "skip" ]
      assert_includes response.body, "You asked to change the weekly lesson"
      assert_includes response.body, "From Sun 20 Dec, every Sun at 9:00 am."
      assert_includes response.body, "No lesson in the week of Sat 2 Jan: Daniel isn&#39;t free at the new time."
      assert_includes response.body, "Take back request"
    end
  end

  test "moving the lessons until a date" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move", params: { scope: "until", until_on: "2027-01-02" }
      assert_includes response.body, "Move the lessons from Sat 19 Dec to Sat 2 Jan"
      assert_includes response.body, "From Sat 19 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am."
      assert_includes response.body, %(name="until_on" value="2027-01-02")

      post "#{page}/move", params: { scope: "until", until_on: "2027-01-02", times: [ "2026-12-20T09:00:00+08:00" ] }
      follow_redirect!
      request = RescheduleRequest.find_by!(lesson: lesson, requested_by: users(:lisa))
      assert_equal [ "until", Date.new(2027, 1, 2) ], [ request.scope, request.until_on ]
      assert_includes response.body, "From Sun 20 Dec until Sun 3 Jan, every Sun at 9:00 am. After that, back to Saturdays at 11:00 am."

      Reschedules::Answer.new(request, by: users(:daniel), accept: true, now: Time.current).call
      assert_equal [ t("2026-12-20 09:00"), t("2027-01-03 09:00") ], [ lesson.reload.starts_at, lessons(:chloe_jan_2).reload.starts_at ]
    end
  end

  test "a time that isn't free for a weekly change goes back to the same picker" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { scope: "all_later", times: [ "2026-12-13T08:00:00+08:00" ] }
      assert_redirected_to "#{page}/move?scope=all_later"
      post "#{page}/move", params: { scope: "until", until_on: "2027-01-02", times: [ "2026-12-13T08:00:00+08:00" ] }
      follow_redirect!
      assert_select "h1", "Move the lessons from Sat 19 Dec to Sat 2 Jan"
      post "#{page}/move", params: { scope: "until", until_on: "2027-01-02", times: [ "2026-12-20T09:00:00+08:00", "2026-12-20T10:00:00+08:00" ] }
      assert_redirected_to page
      follow_redirect!
      assert_includes response.body, "A change to a weekly lesson offers one new time. To offer several, move this lesson only."
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end
  end

  test "not found: someone else's lesson or request; signed out goes home" do
    other = lessons(:alex_next_sunday)
    get "#{page}/move"
    assert_redirected_to student_home_page_path(return_to: request.path)
    post "#{page}/move"
    assert_redirected_to "/home"
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{other.id}/move"
      assert_response :not_found
      post "/home/lessons/#{other.id}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      assert_response :not_found
      post "/home/lessons/#{other.id}/requests/#{reschedule_requests(:alex_moves_sunday).id}/take_back"
      assert_response :not_found
      coach_request = Reschedules::Propose.new(coach, lessons(:chloe_today), times: [ t("2026-12-13 09:00") ], now: Time.current).call
      post "/home/lessons/#{lessons(:chloe_today).id}/requests/#{coach_request.id}/take_back"
      assert_response :not_found
      assert_equal "waiting", coach_request.reload.status
    end
  end
end
