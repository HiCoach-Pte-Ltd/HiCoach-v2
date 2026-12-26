require "test_helper"

class Coach::LessonDetailsTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def edit(fixture, **params) = Lessons::EditDetails.new(coach, lessons(fixture), ActionController::Parameters.new(params), now: now).call
  def details(fixture, at: now) = Coach::LessonDetails.new(coach, fixture.is_a?(Lesson) ? fixture : lessons(fixture), now: at).call

  test "Chloe's lesson, as the Lesson-details board" do
    d = details(:chloe_today)
    assert_equal [ "Chloe's backhand", "1 h of Lisa's credit reserved" ], [ d[:title], d.dig(:payment, :line) ]
    assert_equal %w[reschedule message report_weather cancel skip_week student_holiday], d[:actions]
    assert_equal({ id: learners(:chloe).id, name: "Chloe" }, d[:learner])
  end

  test "Add to calendar: a link to the lesson's calendar file while HiCoach doesn't keep the coach's Google Calendar" do
    url = details(:marcus_today)[:calendar_file_url]
    assert url.start_with?(WebAddress.url("calendar/lesson?t="))
    assert_equal lessons(:marcus_today), LessonCalendarFile.find("lesson", Rack::Utils.parse_query(URI(url).query)["t"])
    assert_nil details(:marcus_today, at: t("2026-12-12 10:30"))[:calendar_file_url]
  end

  test "the payment says what the payer can still book with" do
    CreditBatch.create!(payer: users(:lisa), coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 150,
                        added_at: t("2026-12-01 10:00"), expires_on: Date.new(2027, 11, 30))
    assert_equal "Lisa has 2 h 30 min of tennis credit left, expires 30 Nov 2027", details(:chloe_today).dig(:payment, :credit_left)
    assert_nil details(:marcus_today).dig(:payment, :credit_left)
  end

  test "a lesson paid with credit from the old app says why the wallet doesn't grow" do
    note = -> { details(@lesson.reload).dig(:payment, :note) }
    batch = give_credit(users(:sarah_koh), 60, source: "refund")
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    Credits::TopUp.call(batch)
    assert_equal [ 60, nil ], [ @lesson.reload.reserved_credit_minutes, note.call ]

    batch.update!(source: "moved")
    assert_equal "Credit from the old app adds nothing to your wallet.", note.call

    Lessons::CancelByStudent.new(users(:sarah_koh), @lesson, scope: "this_lesson", now: now).call
    assert_nil note.call, "it went back to the student"
  end

  test "a lesson paid for in the old app says that it adds nothing to the wallet, unless it was taught there" do
    lesson = lessons(:marcus_today)
    lesson.update!(paid_in_old_app: true)
    money = -> { details(lesson.reload)[:payment].values_at(:line, :note) }
    moved = V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: lesson.starts_at - 1.day)
    2.times do
      assert_equal [ "Paid in the old app", "A lesson paid for in the old app adds nothing to your wallet." ], money.call
      lesson.update_columns(status: "completed")
    end

    moved.update!(created_at: lesson.ends_at + 1.day)
    assert_equal [ "Paid in the old app", nil ], money.call
    lesson.update_columns(paid_in_old_app: nil)
    assert_equal [ "Handled in the old app", nil ], money.call, "given back there, or still to be"
  end

  test "a lesson cancelled in the old app says nothing of a charge, which v2 doesn't know" do
    lesson = lessons(:marcus_today)
    Cancellation.create!(lesson: lesson, reason: "coach", inside_window: false, cancelled_at: now - 1.day, cancelled_by: coach.user, detail: "unwell")
    lesson.update!(status: "cancelled")
    money = -> { details(lesson.reload).then { [ _1.dig(:cancellation, :reason_line), _1.dig(:payment, :line) ] } }
    assert_equal [ "Your reason: Sick. Marcus isn't charged.", "Nothing charged to Marcus's card" ], money.call

    V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: now)
    assert_equal [ "Your reason: Sick.", nil ], money.call
    with_payments { assert_equal [ "Your reason: Sick.", nil ], money.call }
  end

  # Two figures for "left" under one another would say the same twice, or disagree once more credit is used.
  test "a payment line that says what was left has no second line with what is left today" do
    CreditBatch.create!(payer: users(:lisa), coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 150,
                        added_at: t("2026-12-01 10:00"), expires_on: Date.new(2027, 11, 30))
    lessons(:chloe_today).update!(status: "completed", credit_left_minutes: 150)
    assert_equal [ "1 credit used, 2.5 left", nil ], details(:chloe_today)[:payment].values_at(:line, :credit_left)
    lessons(:chloe_today).update!(credit_left_minutes: nil)
    assert_equal [ "1 credit used", "Lisa has 2 h 30 min of tennis credit left, expires 30 Nov 2027" ],
                 details(:chloe_today)[:payment].values_at(:line, :credit_left), "a lesson from before what was left was kept"
  end

  test "Chloe's lesson: sport, court, notes, series line and payment figures" do
    d = details(:chloe_today)
    assert_equal [ "Tennis", "student" ], [ d[:sport_name], d[:court_booker] ]
    assert_equal({ credit_minutes: 60, card_cents: 0, line: "1 h of Lisa's credit reserved", note: nil, credit_left: nil },
                 d[:payment])
    assert_equal({ private: "Unit #12-04, tell the guard it's the tennis coach",
                   for_student: "Two-handed backhand today. Bring water.",
                   from_student: "Chloe has school team trials in January.",
                   private_from: nil, for_student_from: nil, for_student_hidden: false }, d[:notes])
    assert_equal({ id: recurring_series(:chloe_saturdays).id, weekday: 6, start_time: "11:00",
                   repeats_line: "Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec." },
                 d[:series].except(:until_choices, :skip_choices))
    assert_equal Coach::LessonCard.call(lessons(:chloe_today)), d[:lesson]
    assert_nil d[:original_starts_at]
    assert_equal [ nil, nil, nil ], d.values_at(:reschedule, :cancellation, :weather)
  end

  test "a lesson with no notes of its own shows the notes from the student's previous lesson" do
    notes = details(:chloe_dec_19)[:notes]
    assert_equal [ "Unit #12-04, tell the guard it's the tennis coach", "Sat 12 Dec" ], notes.values_at(:private, :private_from)
    assert_equal [ "Two-handed backhand today. Bring water.", "Sat 12 Dec" ], notes.values_at(:for_student, :for_student_from)
    assert_nil notes[:from_student]
  end

  test "the coach reads that someone who is no longer the child's parent doesn't see the other parent's lesson's note" do
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), users(:alex), now: Time.current)
    lessons(:chloe_dec_19).update_columns(payer_id: users(:alex).id)
    assert_equal [ "Sat 12 Dec", false ], details(:chloe_dec_19)[:notes].values_at(:for_student_from, :for_student_hidden)

    GuardianLink.where(parent: users(:alex)).delete_all
    assert_equal [ "Sat 12 Dec", true ], details(:chloe_dec_19)[:notes].values_at(:for_student_from, :for_student_hidden)
    edit(:chloe_dec_19, note_for_student: "Serve today")
    assert_equal [ nil, false ], details(:chloe_dec_19)[:notes].values_at(:for_student_from, :for_student_hidden), "the lesson's own note"
  end

  test "a note the coach changes is the lesson's own; each note is looked up on its own" do
    edit(:chloe_dec_19, private_note: "Court 3 this week")
    notes = details(:chloe_dec_19)[:notes]
    assert_equal [ "Court 3 this week", nil ], notes.values_at(:private, :private_from)
    assert_equal [ "Two-handed backhand today. Bring water.", "Sat 12 Dec" ], notes.values_at(:for_student, :for_student_from)
    # The next lesson takes the latest note written: Dec 19's private note, Dec 12's note for the student.
    later = details(:chloe_jan_2)[:notes]
    assert_equal [ "Court 3 this week", "Sat 19 Dec" ], later.values_at(:private, :private_from)
    assert_equal [ "Two-handed backhand today. Bring water.", "Sat 12 Dec" ], later.values_at(:for_student, :for_student_from)
  end

  test "a note the coach empties stays empty, on that lesson and the ones after it" do
    edit(:chloe_dec_19, note_for_student: "")
    assert_equal [ nil, nil ], details(:chloe_dec_19)[:notes].values_at(:for_student, :for_student_from)
    assert_equal [ nil, nil ], details(:chloe_jan_2)[:notes].values_at(:for_student, :for_student_from)
  end

  test "a previous note comes from the same student and sport, and only a lesson still to come shows one" do
    # Marcus has no earlier lesson with Daniel: nothing of Chloe's shows on his.
    assert_equal [ nil, nil ], details(:marcus_today)[:notes].values_at(:for_student, :for_student_from)
    # Chloe's Dec 19 lesson, looked at after it has ended, shows only its own notes.
    assert_equal [ nil, nil ], details(:chloe_dec_19, at: t("2026-12-19 13:00"))[:notes].values_at(:private, :private_from)
    # A lesson in another sport doesn't take the tennis notes.
    lessons(:chloe_dec_19).update!(sport: Sport.find_or_create_by!(name: "Pickleball"))
    assert_equal [ nil, nil ], details(:chloe_dec_19)[:notes].values_at(:private, :private_from)
  end

  test "a previous note is this coach's own about this student, not another coach's and not another student's" do
    create_confirmed(learner: :chloe, payer: users(:lisa), coach_profile: coach_profiles(:new_coach), starts_at: t("2026-12-18 17:00"),
                     ends_at: t("2026-12-18 18:00"), coach_private_note: "Ben's own", coach_note_for_student: "Ben's words for Lisa")
    shown = %i[private private_from for_student for_student_from]
    assert_equal [ "Unit #12-04, tell the guard it's the tennis coach", "Sat 12 Dec", "Two-handed backhand today. Bring water.", "Sat 12 Dec" ],
                 details(:chloe_dec_19)[:notes].values_at(*shown)
    assert_equal [ nil ] * 4, details(:priya_next_sunday)[:notes].values_at(*shown)
  end

  test "James Wong's late cancellation offers twelve 5-minute amounts, the last as drawn" do
    d = details(:james_wong_cancelled)
    assert_equal "S$80 charged to James's card", d.dig(:cancellation, :charged_line)
    waiver = d.dig(:cancellation, :waiver)
    assert_equal [ 12, "of 1 h", nil ], [ waiver[:options].size, waiver[:of_line], waiver[:current_minutes] ]
    assert_equal [ "35 min", "Give back 35 min" ], waiver[:options][6].values_at(:label, :button)
    assert_equal "Waive late cancellation", waiver[:options].last[:button]
    assert_equal %w[waive], d[:actions]
  end

  test "James Wong's waiver lines: a part as time of credit, the whole lesson as drawn" do
    waiver = details(:james_wong_cancelled).dig(:cancellation, :waiver)
    assert_equal 60, waiver[:max_minutes]
    assert_equal({ minutes: 35, label: "35 min", button: "Give back 35 min",
                   lines: [ "James gets 35 min of credit back with you.", "Your earnings for this lesson don't change." ] },
                 waiver[:options][6])
    assert_equal [ "James gets this lesson back as 1 h of credit with you.",
                   "Your earnings for this lesson don't change." ], waiver[:options].last[:lines]
  end

  test "before giving credit back to somebody whose account is shut, the coach reads that it can't be booked with" do
    lines = -> { details(:james_wong_cancelled).dig(:cancellation, :waiver, :options).map { _1[:lines].last }.uniq }
    james = lessons(:james_wong_cancelled).payer
    james.update!(closed_at: now)
    assert_equal [ "James's account is closed, so credit you give back here can't be booked with." ], lines.call
    james.update!(closed_at: nil, switched_off_at: now)
    assert_equal [ "James's account is switched off, so credit you give back here can't be booked with until the account is on again." ], lines.call
  end

  test "James Wong's cancellation: who, when, the window and the payment" do
    c = details(:james_wong_cancelled)[:cancellation]
    assert_equal [ "student", "2026-12-12T08:30:00+08:00", "student", true, 24 ],
                 c.values_at(:reason, :cancelled_at, :cancelled_by, :inside_window, :window_hours)
    assert_equal [ nil, nil, nil ], c.values_at(:waived_minutes, :waived_at, :waived_line)
    assert_equal({ credit_minutes: 0, card_cents: 8000, line: "S$80 charged to James's card", note: nil, credit_left: nil },
                 details(:james_wong_cancelled)[:payment])
  end

  test "a waiver already given is the current amount" do
    cancellations(:james_wong_late).update!(waived_minutes: 35, waived_at: now, waived_by: users(:daniel))
    c = details(:james_wong_cancelled)[:cancellation]
    assert_equal [ 35, "2026-12-12T08:45:00+08:00", 35 ], [ c[:waived_minutes], c[:waived_at], c.dig(:waiver, :current_minutes) ]
  end

  test "no waiver and no waive action 2 weeks after the lesson's end" do
    d = details(:james_wong_cancelled, at: lessons(:james_wong_cancelled).ends_at + 14.days + 60)
    assert_nil d.dig(:cancellation, :waiver)
    assert_empty d[:actions]
  end

  test "a cancellation that isn't charged has no charged line and no waiver" do
    lesson = lessons(:priya_next_sunday)
    lesson.update!(status: "cancelled")
    Cancellation.create!(lesson: lesson, cancelled_by: users(:daniel), reason: "coach", inside_window: true)
    d = details(lesson)
    assert_equal [ "coach", nil, nil ], d[:cancellation].values_at(:cancelled_by, :charged_line, :waiver)
    assert_equal "Nothing charged to Priya's card", d.dig(:payment, :line)
    assert_empty d[:actions]
  end

  test "a lesson a holiday cancelled says whose holiday it was, its dates and who pays" do
    lesson = lessons(:chloe_today)
    dates = { starts_on: "2026-12-12", ends_on: "2026-12-14" }
    away = StudentHoliday.create!(learner: lesson.learner, set_by: users(:lisa), **dates)
    lesson.update_columns(status: "cancelled")
    cancellation = Cancellation.create!(lesson: lesson, reason: "student_holiday", student_holiday: away, cancelled_by: users(:lisa),
                                        inside_window: true, cancelled_at: now)
    line = -> { details(Lesson.find(lesson.id))[:cancellation][:reason_line] }
    assert_equal "For Chloe's holiday, Sat 12 – Mon 14 Dec. Counts as Lisa's late cancellation.", line.call
    cancellation.update!(inside_window: false, student_holiday: nil)
    assert_equal "For Chloe's holiday. Lisa isn't charged.", line.call
    cancellation.update!(reason: "coach_holiday", cancelled_by: users(:daniel), coach_holiday: CoachHoliday.create!(coach_profile: coach, set_at: now, **dates))
    assert_equal "For your holiday, Sat 12 – Mon 14 Dec. Lisa isn't charged.", line.call
    cancellation.coach_holiday.update!(starts_on: "2026-12-13")
    assert_equal "For your holiday. Lisa isn't charged.", line.call
  end

  test "a code that takes the whole price says there is nothing to pay, and whose code it was" do
    lesson = lessons(:priya_next_sunday)
    lesson.update!(promo_code: PromoCode.create!(code: "FREEHIT", percent_off: 100, coach_profile: coach))
    assert_equal [ "Nothing to pay", "Priya used your code FREEHIT: S$80 off." ], details(lesson)[:payment].values_at(:line, :note)
    lesson.update!(promo_code: nil, rate_cents: 0)
    assert_nil details(lesson).dig(:payment, :line)
  end

  def cancelled_by_coach(reason, inside_window:, detail: nil, note: nil)
    lesson = lessons(:priya_next_sunday)
    lesson.update!(status: "cancelled")
    Cancellation.create!(lesson: lesson, cancelled_by: users(:daniel), reason: reason, inside_window: inside_window,
                         detail: detail, note: note)
    details(lesson).dig(:cancellation, :reason_line)
  end

  test "a coach's cancellation says whose it counts as: the student asked, inside the window" do
    assert_equal "Priya asked to cancel: Can't make it anymore. Counts as Priya's late cancellation.",
                 cancelled_by_coach("student", inside_window: true, detail: "cant_make_it")
  end

  test "a coach's cancellation says whose it counts as: the student asked, before the window" do
    assert_equal "Priya asked to cancel. Priya isn't charged.", cancelled_by_coach("student", inside_window: false)
  end

  test "a coach's cancellation says whose it counts as: the coach's own reason" do
    assert_equal "Your reason: Sick. Away all week. Priya isn't charged.",
                 cancelled_by_coach("coach", inside_window: true, detail: "unwell", note: "Away all week.")
    assert_equal "Inside your 24-hour cancellation window", details(:james_wong_cancelled).dig(:cancellation, :reason_line)
  end

  test "what a student gave as the reason reads as theirs, not the coach's" do
    lesson = lessons(:priya_next_sunday)
    lesson.update!(status: "cancelled")
    cancellation = Cancellation.create!(lesson: lesson, cancelled_by: lesson.payer, reason: "student", inside_window: true, note: "Fever, sorry.")
    assert_equal "Priya's reason: Fever, sorry", details(lesson).dig(:cancellation, :reason_line)
    cancellation.update!(note: nil)
    assert_equal "Inside your 24-hour cancellation window", details(lesson.reload).dig(:cancellation, :reason_line)
    lesson.update_columns(cancellation_night_before_minute: 20 * 60)
    assert_equal "Inside your cancellation window (from 8 pm the night before)", details(lesson.reload).dig(:cancellation, :reason_line)
    cancellation.update!(inside_window: false)
    assert_nil details(lesson.reload).dig(:cancellation, :reason_line)
  end

  test "a cancellation nobody gave a reason for says what happened" do
    lesson = lessons(:priya_next_sunday)
    lesson.update!(status: "cancelled")
    cancellation = Cancellation.create!(lesson: lesson, reason: "no_answer_from_coach", inside_window: false)
    line = lambda do |reason, by: nil|
      cancellation.update!(reason: reason, cancelled_by: by)
      details(Lesson.find(lesson.id)).dig(:cancellation, :reason_line)
    end
    assert_equal "You didn't answer in time", line.call("no_answer_from_coach")
    assert_equal "Nobody accepted this lesson before it ended", line.call("no_answer_from_student")
    assert_equal "Another booking took this time", line.call("another_booking_accepted")
    assert_equal "The weekly lessons stopped: the payment couldn't be held 3 times", line.call("series_cancelled")
    assert_equal "The request was taken back", line.call("request_withdrawn", by: lesson.payer)
    assert_equal "The lesson was declined", line.call("link_declined", by: lesson.payer)
    assert_equal "For the weather", line.call("weather", by: users(:daniel))
    # The coach didn't come: never the student's late cancellation. The app says there is no penalty point.
    cancellation.update!(inside_window: true)
    assert_nil line.call("coach_no_show", by: lesson.payer)
  end

  test "what the cancel sheet offers: weather from 2 hours before the start, and for one lesson only" do
    assert_equal({ withdraw: false, reasons: { "this_lesson" => %w[student_asked other], "all_later" => %w[student_asked other] } },
                 details(:chloe_today)[:cancel])
    close = details(:chloe_today, at: t("2026-12-12 09:00"))[:cancel]
    assert_equal [ %w[weather student_asked other], %w[student_asked other] ], close[:reasons].values_at("this_lesson", "all_later")
    assert_equal({ withdraw: false, reasons: { "this_lesson" => %w[student_asked other] } }, details(:priya_next_sunday)[:cancel])
  end

  test "nothing to offer once the lesson can't be cancelled" do
    assert_nil details(:james_wong_cancelled)[:cancel]
    assert_nil details(:marcus_today, at: t("2026-12-12 09:00"))[:cancel]
  end

  test "a lesson link the student hasn't accepted is withdrawn: no reasons to pick" do
    lessons(:priya_next_sunday).update!(status: "waiting_for_student")
    d = details(:priya_next_sunday)
    assert_equal({ withdraw: true, reasons: { "this_lesson" => [] } }, d[:cancel])
    assert_includes d[:actions], "cancel"
  end

  test "the coach's typed reason is shown with the cancellation" do
    lesson = lessons(:priya_next_sunday)
    lesson.update!(status: "cancelled")
    Cancellation.create!(lesson: lesson, cancelled_by: users(:daniel), reason: "coach", inside_window: true, note: "The court is closed")
    assert_equal "The court is closed", details(lesson).dig(:cancellation, :note)
    assert_nil details(:james_wong_cancelled).dig(:cancellation, :note)
  end

  test "a lesson with a waiting reschedule cannot be rescheduled again" do
    d = details(:alex_next_sunday)
    assert_equal "student", d.dig(:reschedule, :requested_by)
    refute_includes d[:actions], "reschedule"
  end

  test "a lesson a waiting series change covers can't be rescheduled; a later one it doesn't cover can (review 7)" do
    RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:daniel), new_starts_at: t("2026-12-13 09:00"),
                              new_ends_at: t("2026-12-13 10:00"), scope: "until", until_on: Date.new(2026, 12, 19))
    refute_includes details(:chloe_dec_19)[:actions], "reschedule"
    assert_includes details(:chloe_jan_2)[:actions], "reschedule"
  end

  test "Alex Tan's waiting request, as asked" do
    r = details(:alex_next_sunday)[:reschedule]
    assert_equal({ id: reschedule_requests(:alex_moves_sunday).id, requested_by: "student", requested_by_name: "Alex",
                   new_starts_at: "2026-12-13T07:00:00+08:00", new_ends_at: "2026-12-13T08:00:00+08:00",
                   scope: "this_lesson", until_on: nil, skipped_dates: [], times: nil, status: "waiting", answered_at: nil,
                   answered_by_name: nil, lines: [ "Alex's note: Family lunch came up, sorry." ] }, r)
    reschedule_requests(:alex_moves_sunday).update!(status: "declined", answered_at: t("2026-12-12 09:00"), answered_by: users(:daniel))
    assert_equal [], details(Lesson.find(lessons(:alex_next_sunday).id)).dig(:reschedule, :lines)
  end

  test "a coach request for one series lesson says the series stays" do
    RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:daniel), new_starts_at: t("2026-12-13 09:00"),
                              new_ends_at: t("2026-12-13 10:00"), scope: "this_lesson")
    r = details(:chloe_today)[:reschedule]
    assert_equal [ "coach", [ "This lesson only.", "The weekly lesson stays on Saturdays.",
                              "Sat 12 Dec, 11:00 am stands until Lisa answers.",
                              "If Lisa declines or doesn't answer in time, the lesson goes ahead as booked. If Lisa accepts, the reserved credit moves with it." ] ],
                 r.values_at(:requested_by, :lines)
  end

  test "a coach request for a card lesson: the card hold moves with it; part credit and part card, both do" do
    RescheduleRequest.create!(lesson: lessons(:priya_next_sunday), requested_by: users(:daniel), new_starts_at: t("2026-12-13 09:00"),
                              new_ends_at: t("2026-12-13 10:00"), scope: "this_lesson")
    assert_equal [ "Sun 13 Dec, 8:00 am stands until Priya answers.",
                   "If Priya declines or doesn't answer in time, the lesson goes ahead as booked. If Priya accepts, the card hold moves with it." ],
                 details(:priya_next_sunday).dig(:reschedule, :lines)
    lessons(:priya_next_sunday).update!(reserved_credit_minutes: 30)
    assert_equal "If Priya declines or doesn't answer in time, the lesson goes ahead as booked. If Priya accepts, the reserved credit and the card hold move with it.",
                 details(:priya_next_sunday).dig(:reschedule, :lines).last
  end

  test "a card that isn't held yet has no hold to move" do
    lesson = lessons(:priya_next_sunday)
    lesson.update!(starts_at: t("2026-12-20 08:00"), ends_at: t("2026-12-20 09:00"))
    RescheduleRequest.create!(lesson: lesson, requested_by: users(:daniel), new_starts_at: t("2026-12-20 09:00"),
                              new_ends_at: t("2026-12-20 10:00"), scope: "this_lesson")
    assert_equal "If Priya declines or doesn't answer in time, the lesson goes ahead as booked.", details(:priya_next_sunday).dig(:reschedule, :lines).last
    lesson.update!(reserved_credit_minutes: 30)
    assert_equal "If Priya declines or doesn't answer in time, the lesson goes ahead as booked. If Priya accepts, the reserved credit moves with it.",
                 details(:priya_next_sunday).dig(:reschedule, :lines).last
  end

  test "once answered, the request's lines no longer say what stands" do
    request = RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:daniel), new_starts_at: t("2026-12-13 09:00"),
                                        new_ends_at: t("2026-12-13 10:00"), scope: "this_lesson")
    request.update!(status: "declined", answered_at: now, answered_by: users(:lisa))
    assert_equal [ "This lesson only.", "The weekly lesson stays on Saturdays." ], details(:chloe_today).dig(:reschedule, :lines)
  end

  test "during a period, one lesson's move says the series stays on the period's day" do
    SeriesPeriod.create!(recurring_series: recurring_series(:chloe_saturdays), from_on: Date.new(2026, 12, 12), until_on: Date.new(2027, 1, 2), offset_minutes: 22 * 60)
    RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:lisa), new_starts_at: t("2026-12-13 10:00"),
                              new_ends_at: t("2026-12-13 11:00"), scope: "this_lesson")
    assert_equal [ "This lesson only.", "The weekly lesson stays on Sundays." ], details(:chloe_today).dig(:reschedule, :lines)
  end

  test "the series' next 26 dates to change it until, but a skipped one, each with what follows it (review 4)" do
    choices = details(:chloe_today).dig(:series, :until_choices)
    assert_equal 25, choices.size
    assert_not_includes choices.pluck(:date), "2026-12-26", "Daniel's holiday skipped it"
    assert_equal({ date: "2026-12-19", label: "Sat 19 Dec", caption: "After it, Chloe's lessons go back to Saturdays at 11:00 am." }, choices.first)
    assert_equal "2027-06-12", choices.last[:date]
  end

  test "a weekly lesson moved for good says its new day and time everywhere it is named" do
    series = recurring_series(:chloe_saturdays)
    SeriesPeriod.create!(recurring_series: series, from_on: Date.new(2026, 12, 12), offset_minutes: 28 * 60)
    series.update!(ends_on: Date.new(2027, 2, 27))
    lessons(:chloe_today).move_to!(t("2026-12-13 15:00"), t("2026-12-13 16:00"))
    shown = details(:chloe_today)
    assert_equal "Chloe's lesson repeats every Sun at 3:00 pm until Sun 28 Feb. This one is Sun 13 Dec.", shown.dig(:series, :repeats_line)
    assert_equal [ 7, "15:00" ], shown[:series].values_at(:weekday, :start_time)
    assert_equal 7, shown.dig(:lesson, :series, :weekday)
    assert_equal "Sundays at 3:00 pm", Prices::Lines.series_when(series.reload)
    assert_match "Chloe's weekly lesson holds this time.", Copy.held_by_series(series)
    lesson = lessons(:chloe_today).reload
    assert_equal "Every Sunday", Student::LessonPage.new(lesson, users(:lisa), now: now).repeats_line
    assert_match "Chloe's Sunday 3:00 pm lessons with Daniel stop", Student::CancelPage.new(lesson, scope: "all_later", now: now, user: users(:lisa)).intro_lines.first
  end

  test "a weekly lesson moved for a few weeks only keeps its lasting day in prices" do
    series = recurring_series(:chloe_saturdays)
    SeriesPeriod.create!(recurring_series: series, from_on: Date.new(2026, 12, 12), until_on: Date.new(2027, 1, 2), offset_minutes: 22 * 60)
    assert_match "repeats every Sun at 9:00 am.", details(:chloe_today).dig(:series, :repeats_line)
    assert_equal "Saturdays at 11:00 am", Prices::Lines.series_when(series.reload)
  end

  test "during an earlier change for good, the caption names that change's time" do
    SeriesPeriod.create!(recurring_series: recurring_series(:chloe_saturdays), from_on: Date.new(2026, 12, 12), offset_minutes: 22 * 60)
    choice = details(:chloe_today).dig(:series, :until_choices).first
    assert_equal "After it, Chloe's lessons go back to Sundays at 9:00 am.", choice[:caption]
  end

  test "a series change for a period names its weeks and the skipped ones" do
    request = RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:daniel), new_starts_at: t("2026-12-13 09:00"),
                                        new_ends_at: t("2026-12-13 10:00"), scope: "until", until_on: Date.new(2027, 1, 2))
    request.reschedule_request_weeks.create!(usual_starts_at: t("2026-12-26 11:00"), choice: "skip")
    request.reschedule_request_weeks.create!(usual_starts_at: t("2026-12-19 11:00"), choice: "move",
                                             new_starts_at: t("2026-12-19 17:00"), new_ends_at: t("2026-12-19 18:00"))
    r = details(:chloe_today)[:reschedule]
    assert_equal [ "2027-01-02", [ "2026-12-26" ] ], r.values_at(:until_on, :skipped_dates)
    assert_equal [ "These weeks: Sat 12 Dec – Sat 2 Jan.", "Skipped: Sat 26 Dec.",
                   "Chloe's lessons stay on Saturdays at 11:00 am until Lisa answers.",
                   "If Lisa declines or doesn't answer in time, the lesson goes ahead as booked. If Lisa accepts, the reserved credit moves with it." ], r[:lines]
    lessons(:chloe_today).move_to!(t("2026-12-13 09:00"), t("2026-12-13 10:00"))   # accepted: the weeks start from the usual date
    request.update!(status: "accepted", answered_at: now, answered_by: users(:lisa))
    assert_equal [ "These weeks: Sat 12 Dec – Sat 2 Jan.", "Skipped: Sat 26 Dec." ], details(:chloe_today).dig(:reschedule, :lines)
  end

  test "a change to all later lessons" do
    RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:daniel), new_starts_at: t("2026-12-13 09:00"),
                              new_ends_at: t("2026-12-13 10:00"), scope: "all_later")
    assert_equal "This and all future lessons.", details(:chloe_today).dig(:reschedule, :lines).first
  end

  test "the latest request is shown, whatever its status" do
    request = reschedule_requests(:alex_moves_sunday)
    request.update!(status: "declined", answered_at: t("2026-12-12 08:00"), answered_by: users(:daniel))
    d = details(:alex_next_sunday)
    assert_equal [ "declined", "2026-12-12T08:00:00+08:00" ], d[:reschedule].values_at(:status, :answered_at)
    assert_includes d[:actions], "reschedule"
  end

  test "a moved lesson says where it was" do
    lessons(:chloe_today).move_to!(t("2026-12-12 16:00"), t("2026-12-12 17:00"))
    assert_equal "2026-12-12T11:00:00+08:00", details(:chloe_today)[:original_starts_at]
  end

  test "a lesson only made longer, or moved back to its first time, doesn't say it moved" do
    lesson = lessons(:chloe_today)
    lesson.move_to!(t("2026-12-12 11:00"), t("2026-12-12 12:30"))
    assert_nil details(:chloe_today)[:original_starts_at]
    lesson.move_to!(t("2026-12-12 16:00"), t("2026-12-12 17:00"))
    assert_equal "2026-12-12T11:00:00+08:00", details(:chloe_today)[:original_starts_at]
    lesson.move_to!(t("2026-12-12 11:00"), t("2026-12-12 12:00"))
    assert_nil details(:chloe_today)[:original_starts_at]
  end

  test "payment lines: a card lesson, and part credit and part card" do
    assert_equal "S$80 on Priya's card", details(:priya_next_sunday).dig(:payment, :line)
    ravi = create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-15 07:00"), ends_at: t("2026-12-15 08:30"), reserved_credit_minutes: 60)
    assert_equal({ credit_minutes: 60, card_cents: 4000, line: "1 h of credit reserved, S$40 on Ravi's card", note: nil,
                   credit_left: nil }, details(ravi)[:payment])
  end

  # The line follows the lesson's state: open, charged (completed or a charged cancellation), or not
  # charged (a free cancellation, a declined or lapsed request).
  def payment_line(lesson, status: nil, cancellation: nil)
    lesson.update!(status: status) if status
    Cancellation.create!(lesson: lesson, reason: cancellation, inside_window: true) if cancellation
    details(lesson).dig(:payment, :line)
  end

  def part_credit_lesson
    create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-15 07:00"), ends_at: t("2026-12-15 08:30"), reserved_credit_minutes: 60)
  end

  test "charged: a completed lesson, by card, by credit and by both" do
    assert_equal "S$80 charged to Priya's card", payment_line(lessons(:priya_next_sunday), status: "completed")
    assert_equal "1 credit used", payment_line(lessons(:chloe_today), status: "completed")
    assert_equal "1 credit used, S$40 charged to Ravi's card", payment_line(part_credit_lesson, status: "completed")
  end

  test "charged: a credit lesson cancelled for weather" do
    assert_equal "1 credit used, 1 credit refunded, 1 left", payment_line(lessons(:chloe_today), status: "cancelled", cancellation: "weather")
    assert_equal "1 credit used, 1 credit refunded, 1 left", details(:chloe_today).dig(:cancellation, :charged_line)
  end

  test "not charged: a free cancellation, a declined and a lapsed request" do
    assert_equal "1 credit refunded", payment_line(lessons(:chloe_today), status: "cancelled", cancellation: "coach")
    assert_equal "1 credit refunded, nothing charged to the card", payment_line(part_credit_lesson, status: "declined")
    assert_equal "Nothing charged to Priya's card", payment_line(lessons(:priya_request), status: "cancelled", cancellation: "no_answer_from_coach")
  end

  test "more than an hour of credit reads in hours and minutes while it is reserved, and in credits once it is used or back" do
    two = create_confirmed(learner: :marcus, starts_at: t("2026-12-15 07:00"), ends_at: t("2026-12-15 08:30"), reserved_credit_minutes: 90)
    assert_equal "1 h 30 min of Marcus's credit reserved", payment_line(two)
    assert_equal "1.5 credits used", payment_line(two, status: "completed")
    two.update!(status: "declined")
    assert_equal "1.5 credits refunded", payment_line(two)
  end

  test "a lesson without a title of its own is a <sport> lesson" do
    assert_equal "Tennis lesson", details(:james_wong_cancelled)[:title]
    lessons(:chloe_today).update!(title: " ")
    assert_equal "Tennis lesson", details(:chloe_today)[:title]
  end

  test "a one-off lesson has no series" do
    assert_nil details(:priya_next_sunday)[:series]
  end

  test "Ravi Nair's series line" do
    assert_equal "Ravi's lesson repeats every Mon at 7:00 pm. This one is Mon 14 Dec.", details(:ravi_nair_dec_14).dig(:series, :repeats_line)
  end

  test "skip choices: up to 12 weeks that can be skipped, this lesson's own week first" do
    choices = details(:chloe_today).dig(:series, :skip_choices)
    assert_equal 12, choices.size
    assert_equal({ date: "2026-12-12", label: "Sat 12 Dec",
                   penalty_line: "You get 1 penalty point for Sat 12 Dec, because the lesson is less than 24 hours away.",
                   shown: "#{t("2026-12-12 11:00").to_i}-1" }, choices.first)
    # Sat 26 Dec is already skipped (a holiday week), so it is not offered.
    assert_not_includes choices.map { _1[:date] }, "2026-12-26"
    assert_equal({ date: "2027-03-06", label: "Sat 6 Mar", penalty_line: nil, shown: "#{t("2027-03-06 11:00").to_i}-0" }, choices.last)
    assert_equal 1, choices.count { _1[:penalty_line] }
  end

  test "a lesson that has started leaves its own week out; a skipped or cancelled week is not offered" do
    choices = details(:chloe_today, at: t("2026-12-12 11:30")).dig(:series, :skip_choices)
    assert_equal "2026-12-19", choices.first[:date]
    series = recurring_series(:chloe_saturdays)
    Series::SkipWeek.call(series, usual_starts_at: t("2026-12-19 11:00"), reason: "coach", now: now)
    choices = details(:chloe_today, at: t("2026-12-12 11:30")).dig(:series, :skip_choices)
    assert_equal "2027-01-02", choices.first[:date]
  end

  test "no skip_week action and no series for an ended series" do
    recurring_series(:chloe_saturdays).update!(status: "cancelled")
    d = details(:chloe_today)
    assert_nil d[:series]
    assert_not_includes d[:actions], "skip_week"
  end

  test "actions follow the lesson's state and the clock" do
    assert_equal %w[message report_weather student_no_show skip_week], details(:chloe_today, at: t("2026-12-12 11:30"))[:actions]
    # At its end the lesson counts as taught: credit can be given back for it.
    assert_equal %w[message student_no_show waive skip_week], details(:chloe_today, at: t("2026-12-12 12:00"))[:actions]
    lessons(:priya_next_sunday).update!(status: "waiting_for_student")
    assert_equal %w[cancel], details(:priya_next_sunday)[:actions]
  end

  def report_weather(stopped_at: "2026-12-12 09:20", lesson: lessons(:marcus_today))
    Weather::Report.new(coach, lesson, stopped_at: t(stopped_at), now: t("2026-12-12 09:25")).call
  end

  test "the lesson details show the weather line and a waiver up to the time played" do
    report_weather
    d = details(:marcus_today, at: t("2026-12-12 09:30"))
    assert_equal "Weather stopped play at 9:20 am: 30 min played. 0.5 credits refunded to Marcus.", d.dig(:weather, :line)
    assert_equal 30, d.dig(:weather, :waiver, :max_minutes)
    assert_equal [ 5, 10, 15, 20, 25, 30 ], d.dig(:weather, :waiver, :options).map { _1[:minutes] }
    assert_includes d[:actions], "waive"
    assert_not_includes d[:actions], "report_weather"
    assert_equal "confirmed", d.dig(:lesson, :status)
  end

  test "the weather hash: times, minutes, no waiver given yet" do
    report_weather
    w = details(:marcus_today, at: t("2026-12-12 09:30"))[:weather]
    assert_equal({ stopped_at: "2026-12-12T09:20:00+08:00", played_minutes: 30, unplayed_minutes: 30, waived_minutes: nil, waived_at: nil,
                   waived_line: nil }, w.except(:line, :waiver))
    assert_equal({ max_minutes: 30, of_line: "of 30 min", current_minutes: nil }, w[:waiver].except(:options))
  end

  test "the whole amount reads as the whole lesson back, the others as credit back" do
    report_weather
    options = details(:marcus_today, at: t("2026-12-12 09:30")).dig(:weather, :waiver, :options)
    assert_equal [ "Marcus gets 5 min of credit back with you.", "Your earnings for this lesson don't change." ], options.first[:lines]
    assert_equal "Give back 5 min", options.first[:button]
    assert_equal [ "Marcus gets the whole lesson back as credit with you.", "Your earnings for this lesson don't change." ], options.last[:lines]
  end

  test "nothing played, nothing to waive, and the line says so" do
    report_weather(stopped_at: "2026-12-12 09:00")
    d = details(:marcus_today, at: t("2026-12-12 09:30"))
    assert_equal "Weather stopped play at 9:00 am: nothing played. 1 credit refunded to Marcus.", d.dig(:weather, :line)
    assert_nil d.dig(:weather, :waiver)
    assert_not_includes d[:actions], "waive"
  end

  test "the waiver ends 2 weeks after the lesson" do
    report_weather
    assert details(:marcus_today, at: t("2026-12-26 10:00")).dig(:weather, :waiver)
    d = details(:marcus_today, at: t("2026-12-26 10:01"))
    assert_nil d.dig(:weather, :waiver)
    assert_not_includes d[:actions], "waive"
  end

  # ---- Credit given back for a lesson that was taught: Alex's on Sun 6 Dec ----

  test "a lesson that was taught can be given back, from 5 min to the whole lesson" do
    d = details(:alex_sun)
    assert_equal [ "waive" ], d[:actions]
    assert_equal [ nil, nil, nil ], d[:refund].values_at(:waived_minutes, :waived_at, :waived_line)
    assert_equal [ 60, "of 1 h", nil ], d[:refund][:waiver].values_at(:max_minutes, :of_line, :current_minutes)
    options = d.dig(:refund, :waiver, :options)
    assert_equal (5..60).step(5).to_a, options.map { _1[:minutes] }
    assert_equal({ minutes: 30, label: "30 min", button: "Give back 30 min",
                   lines: [ "Alex gets 30 min of credit back with you.", "Your earnings for this lesson don't change." ] }, options[5])
    assert_equal({ minutes: 60, label: "1 h", button: "Give back 1 h",
                   lines: [ "Alex gets the whole lesson back as credit with you.", "Your earnings for this lesson don't change." ] }, options.last)
  end

  test "what was given back shows with its date, and can be changed until 2 weeks after the lesson" do
    Waivers::Set.new(coach, lessons(:alex_sun), minutes: 30, now: now).call
    d = details(lessons(:alex_sun).reload)
    assert_equal [ 30, "2026-12-12T08:45:00+08:00", "Given back Sat 12 Dec: 0.5 credits refunded to Alex." ],
                 d[:refund].values_at(:waived_minutes, :waived_at, :waived_line)
    options = d.dig(:refund, :waiver, :options)
    assert_equal [ 30, nil, "Change to 1 h" ], [ d.dig(:refund, :waiver, :current_minutes), options[5][:button], options.last[:button] ]
    assert_equal [ "waive" ], d[:actions]

    late = details(lessons(:alex_sun).reload, at: t("2026-12-20 09:01"))
    assert_equal [ 30, nil ], late[:refund].values_at(:waived_minutes, :waiver)
    assert_empty late[:actions]
  end

  test "no credit to give back on a lesson still to come, one long over, a free one or one weather stopped" do
    assert_nil details(:marcus_today)[:refund]
    old = details(:nov_7_ninety_minutes)
    assert_nil old[:refund]
    assert_empty old[:actions]
    lessons(:priya_done).update!(rate_cents: 0)
    assert_nil details(lessons(:priya_done).reload)[:refund]
    report_weather
    stopped = details(lessons(:marcus_today).reload, at: t("2026-12-12 10:30"))
    assert_nil stopped[:refund]
    assert stopped.dig(:weather, :waiver)
  end
end
