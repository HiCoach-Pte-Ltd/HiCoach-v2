require "test_helper"

# What a second parent sees and can change (spec, "Parents and children", 9 Dec 2026). Sat 12 Dec
# 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday 11:00 am lessons with Daniel (today,
# Sat 19 Dec and Sat 2 Jan). Her husband Tom joined as Chloe's parent through Lisa's link.
class FamilyTest < ActiveSupport::TestCase
  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
  end

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def daniel = users(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
  def today = lessons(:chloe_today)
  def dec_19 = lessons(:chloe_dec_19)

  # What Lisa, who pays, was told about Tom's changes.
  def told = Notification.where(user: lisa, kind: "lesson_changed_by_parent")
  def ask(by, *times) = Reschedules::Ask.new(by, dec_19, times: times, now: now).call
  def answer(request, by:, accept:) = Reschedules::Answer.new(request, by: by, accept: accept, now: now).call
  # Daniel asks to move today's lesson.
  def propose(time) = Reschedules::Propose.new(coach, today, times: [ time ], now: now).call

  test "both parents see every lesson of Chloe, whoever pays, and nobody else's" do
    assert_equal Lesson.where(learner: chloe).pluck(:id).sort, Family.lessons(tom).pluck(:id).sort
    assert_equal [ recurring_series(:chloe_saturdays) ], Family.series(tom).to_a
    assert Family.member?(tom, dec_19)
    assert_not Family.member?(tom, lessons(:alex_next_sunday))
    assert_not Family.member?(users(:alex), dec_19)
    # Alex has a login of his own, so his lessons are his alone.
    GuardianLink.create!(parent: tom, learner: learners(:alex))
    assert_not Family.member?(tom, lessons(:alex_next_sunday))
    assert_equal [ lisa, nil ], [ Family.payer_for(tom, dec_19), Family.payer_for(lisa, dec_19) ]

    # A lesson Tom pays for is Lisa's to see as well.
    dec_19.update!(payer: tom)
    assert_includes Family.lessons(lisa), dec_19
    assert_equal tom, Family.payer_for(lisa, dec_19)
  end

  test "the parent who pays is told what a late cancellation by the other parent costs them, and why" do
    cost = -> { told.order(:created_at).last.data["cost_line"] }
    dec_19.update!(rate_cents: 8000, reserved_credit_minutes: 0)
    Lessons::CancelByStudent.new(tom, dec_19, scope: "this_lesson", now: now).call
    assert_equal "Nothing is charged.", cost.call, "a week before, it is free"

    today.update!(rate_cents: 8000, reserved_credit_minutes: 0)
    Lessons::CancelByStudent.new(tom, today, scope: "this_lesson", now: now, note: "Fever").call
    assert_equal "It was less than 24 hours before the lesson, so you pay S$80 and get no credit.", cost.call
    assert_not told.order(:created_at).last.data.key?("note"), "what Tom wrote is for the coach"
    assert_match(/\ATom cancelled Chloe's lesson on Sat 12 Dec, 11:00 am. It was less than 24 hours before the lesson, so you pay S\$80 and get no credit.\z/,
                 Push::Words.for(told.order(:created_at).last).body)
    assert_not Notification.find_by!(user: daniel, kind: "lesson_cancelled_by_student", lesson: today).data.key?("cost_line")
  end

  test "a free cancellation by the other parent says what becomes of the money held and of the credit" do
    said = -> { Push::Words.for(told.order(:created_at).last).body }
    dec_19.credit_uses.delete_all
    dec_19.update!(rate_cents: 8000, reserved_credit_minutes: 0)
    CardPayment.create!(lesson: dec_19, payer: lisa, payment_card: give_card(lisa), amount_cents: 8000, status: "held", held_at: now, intent_id: "int_free")
    Lessons::CancelByStudent.new(tom, dec_19, scope: "this_lesson", now: now).call
    assert_equal "Tom cancelled Chloe's lesson on Sat 19 Dec, 11:00 am. Nothing is charged. The S$80 held on your card is let go.", said.call

    CreditBatch.where(payer: lisa).delete_all
    give_credit(lisa, 60, expires_on: Date.new(2027, 3, 31))
    paid = travel_to(now) { create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-20 16:00"), ends_at: t("2026-12-20 17:00")) }.reload
    Lessons::CancelByStudent.new(tom, paid, scope: "this_lesson", now: now).call
    assert_equal "Tom cancelled Chloe's lesson on Sun 20 Dec, 4:00 pm. Nothing is charged. Your 1 h of credit comes back, and still expires on 31 Mar 2027.", said.call
  end

  test "several free lessons cancelled at once say it once, and not when one of them has more to say" do
    lessons = [ today, dec_19 ] # and the week after, with 1 h of credit
    lessons.each { |lesson| lesson.credit_uses.delete_all }
    today.update!(starts_at: t("2026-12-18 11:00"), ends_at: t("2026-12-18 12:00"), rate_cents: 8000, reserved_credit_minutes: 60)
    dec_19.update!(rate_cents: 8000, reserved_credit_minutes: 30)
    line = -> { Student::CancelPage.new(today.reload, scope: "all_later", now: now, user: lisa).told_free_line }
    assert_equal "Nothing is charged. Your 2 h 30 min of credit comes back.", line.call
    dec_19.update!(paid_in_old_app: true)
    assert_nil line.call
    dec_19.update!(paid_in_old_app: false)
    Lessons::CancelByStudent.new(tom, today, scope: "all_later", now: now).call
    assert_equal "Tom cancelled Chloe's weekly lessons from Fri 18 Dec on. Nothing is charged. Your 2 h 30 min of credit comes back.", Push::Words.for(told.sole).body
  end

  test "two late lessons cancelled at once are named one by one: what is charged, and what a promo code paid for in full" do
    code = PromoCode.create!(code: "FREE2", coach_profile: coach, percent_off: 100)
    today.update!(rate_cents: 8000, reserved_credit_minutes: 0)
    dec_19.update!(starts_at: t("2026-12-13 08:00"), ends_at: t("2026-12-13 09:00"), rate_cents: 8000, reserved_credit_minutes: 0, promo_code: code)
    Lessons::CancelByStudent.new(tom, today, scope: "all_later", now: now).call
    assert_equal "Tom cancelled Chloe's weekly lessons from Sat 12 Dec on. The lesson on Sat 12 Dec is a late cancellation, so it is charged. " \
                 "The lesson on Sun 13 Dec is a late cancellation. FREE2 took off the whole price, so nothing is charged.", Push::Words.for(told.sole).body
  end

  test "a parent who is removed sees Chloe's lessons no more" do
    ParentLinks.remove(lisa, chloe, tom.id)
    assert_empty Family.lessons(tom)
    assert_not Family.member?(tom, dec_19)
    assert_raises(ArgumentError) { Lessons::CancelByStudent.new(tom, dec_19, scope: "this_lesson", now: now).call }
    assert_equal "confirmed", dec_19.reload.status
  end

  # Tom has a lesson of his own for Chloe on Sun 20 Dec, so he stays on Daniel's Students list. Lisa removes him.
  def tom_removed_with_a_lesson
    sunday = create_confirmed(learner: :chloe, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"), payer: tom)
    CoachStudent.create!(coach_profile: coach, payer: tom, learner: chloe, joined_on: Date.new(2026, 12, 1))
    ParentLinks.remove(lisa, chloe, tom.id)
    sunday
  end

  test "a removed parent hears of their own lessons only: a no-show, a disagreement, a coach's holiday" do
    sunday = tom_removed_with_a_lesson
    [ today, sunday ].each do |lesson|
      at = lesson.starts_at + 10.minutes
      NoShows::Report.new(lesson.payer, lesson, now: at).call
      NoShows::Answer.new(lesson, by: daniel, agree: false, now: at).call
    end
    heard = Notification.where(kind: "no_show_declined").map { [ _1.user, _1.lesson ] }
    assert_equal [ [ lisa, today ], [ lisa, sunday ], [ tom, sunday ] ].to_set, heard.to_set
    assert_equal [ [ lisa ], [ lisa, tom ].to_set ], [ StudentHolidays.told_of(today), StudentHolidays.told_of(sunday).to_set ]
  end

  test "a coach's holiday tells a removed parent who still pays only of what is theirs" do
    tom_removed_with_a_lesson
    plan = StudentHolidays::Set.new(daniel, learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 20), now: now, coach: coach)
    holiday = plan.call.sole
    dates = Notification.where(kind: "student_holiday_set").to_h { |n| [ n.user, n.data["lessons"].map { _1["starts_at"].first(10) } ] }
    assert_equal({ lisa => %w[2026-12-19 2026-12-20], tom => %w[2026-12-20] }, dates)

    # Taking it away brings back Lisa's Saturday: nothing of Tom's.
    change = StudentHolidays::Change.new(holiday, by: daniel, now: now)
    change.call
    assert_equal [ lisa ], Notification.where(kind: "student_holiday_removed").map(&:user)
    assert_match "Lisa has been told.", Coach::StudentHolidayChangeReview.changed_notice(change)
  end

  test "Tom asked to move Lisa's lesson and is then removed: only Lisa hears Daniel's answer" do
    request = ask(tom, t("2026-12-13 09:00"))
    ParentLinks.remove(lisa, chloe, tom.id)
    answer(request, by: daniel, accept: true)
    assert_equal [ lisa ], Notification.where(kind: "reschedule_accepted").map(&:user)
  end

  test "a class tells a removed parent nothing of the place Chloe has in it" do
    tom_removed_with_a_lesson
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 1, rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 },
                                         { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }
    group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    GroupClasses::Join.new(group_class, lisa, now: now, child_names: [ "Chloe" ]).call
    assert_equal [ { name: "Chloe", in: true } ], GroupClasses::Page.new(group_class, lisa, now: now).children(GroupClasses::Join)
    assert_empty GroupClasses::Page.new(group_class, tom, now: now).children(GroupClasses::Join)

    # Nor does Daniel's answer to Lisa's report about that place.
    place = group_class.places.confirmed.sole
    at = group_class.starts_at + 10.minutes
    NoShows::Report.new(lisa, place, now: at).call
    NoShows::Answer.new(place, by: daniel, agree: false, now: at).call
    assert_equal [ lisa ], Notification.where("kind LIKE '%no_show_declined'").map(&:user)
  end

  test "Tom cancels today's lesson late: it is charged to Lisa, who pays, and she is told" do
    Lessons::CancelByStudent.new(tom, today, scope: "this_lesson", now: now).call
    cancellation = today.reload.cancellation
    assert_equal [ "cancelled", lisa, tom, "student", true ],
                 [ today.status, today.payer, cancellation.cancelled_by, cancellation.reason, cancellation.charged? ]
    assert Notification.exists?(user: daniel, kind: "lesson_cancelled_by_student", lesson: today)
    assert_equal "Tom", Coach::LessonDetails.new(coach, today, now: now).call.dig(:cancellation, :cancelled_by_name), "the coach reads who cancelled"
    note = told.sole
    assert_equal today, note.lesson
    assert_equal [ "cancelled", "Tom Lee", "Chloe", "2026-12-12T11:00:00+08:00", "this_lesson", [ true ] ],
                 [ *note.data.values_at("change", "parent_name", "learner_name", "starts_at", "scope"), note.data["lessons"].map { _1["charged"] } ]
  end

  test "Tom asks for one of several times: Lisa is told how many" do
    ask(tom, t("2026-12-13 09:00"), t("2026-12-16 07:00"))
    assert_equal 2, told.sole.data["times"].size
    assert_equal "Tom asked Daniel to move Chloe's lesson on Sat 19 Dec, 11:00 am to one of 2 new times.", Push::Words.for(told.sole).body
  end

  test "Lisa cancelling her own lesson tells the coach, and Tom that it is off" do
    Lessons::CancelByStudent.new(lisa, dec_19, scope: "this_lesson", now: now).call
    assert_empty told
    assert_equal %w[child_lesson_changed], Notification.where(user: tom).pluck(:kind)
  end

  test "Tom asks to move a lesson: Daniel has the request and Lisa is told; both hear Daniel's answer" do
    request = ask(tom, t("2026-12-13 09:00"))
    assert_equal [ tom, "waiting" ], [ request.requested_by, request.status ]
    assert Notification.exists?(user: daniel, kind: "reschedule_requested", lesson: dec_19)
    assert_equal "Tom", Coach::LessonDetails.new(coach, dec_19, now: now).call.dig(:reschedule, :requested_by_name), "the coach reads who asked"
    assert_equal [ "asked_to_move", "Tom Lee", "Chloe", "2026-12-19T11:00:00+08:00", "2026-12-13T09:00:00+08:00" ],
                 told.sole.data.values_at("change", "parent_name", "learner_name", "starts_at", "new_starts_at")

    assert_equal "Tom asked Daniel to move Chloe's lesson on Sat 19 Dec, 11:00 am to Sun 13 Dec, 9:00 am.", Push::Words.for(told.sole).body

    answer(request, by: daniel, accept: true)
    assert_equal t("2026-12-13 09:00"), dec_19.reload.starts_at
    assert_equal daniel, LessonEvent.for(dec_19).find_by!(kind: "moved").user, "the history says who said yes"
    assert_equal [ lisa, tom ].sort_by(&:id), Notification.where(kind: "reschedule_accepted", lesson: dec_19).map(&:user).sort_by(&:id)
    assert_equal 1, told.count
  end

  test "Daniel declining Tom's request tells both parents" do
    answer(ask(tom, t("2026-12-13 09:00")), by: daniel, accept: false)
    assert_equal [ lisa, tom ].sort_by(&:id), Notification.where(kind: "reschedule_declined", lesson: dec_19).map(&:user).sort_by(&:id)
    assert_equal t("2026-12-19 11:00"), dec_19.reload.starts_at
  end

  test "the time Tom asked for goes to someone else: both parents hear it, and the lesson stays" do
    request = ask(tom, t("2026-12-13 09:00"))
    booking = create_request(learner: :marcus, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"))
    Requests::AcceptBooking.new(coach, booking, now: now).call
    assert_equal [ "declined", t("2026-12-19 11:00") ], [ request.reload.status, dec_19.reload.starts_at ]
    assert_equal [ lisa, tom ].sort_by(&:id), Notification.where(kind: "time_taken", lesson: dec_19).map(&:user).sort_by(&:id)
  end

  test "both parents hear what Daniel says to a weather report, whoever made it" do
    { "weather_report_accepted" => [ today, true ], "weather_report_declined" => [ dec_19, false ] }.each do |kind, (lesson, agree)|
      Weather::StudentReport.new(tom, lesson, stopped_at: nil, now: lesson.starts_at - 1.hour).call
      Weather::AnswerStudentReport.new(lesson, agree: agree, now: lesson.starts_at - 50.minutes, by: daniel).call
      assert_equal [ lisa, tom ].sort_by(&:id), Notification.where(kind: kind, lesson: lesson).map(&:user).sort_by(&:id)
    end
  end

  test "Tom answers Daniel's request to move a lesson, and Lisa is told" do
    request = propose(t("2026-12-13 09:00"))
    assert_equal request, Student::RequestCard.for(today, tom, now: now).request
    assert_nil Student::RequestCard.for(today, users(:alex), now: now)
    answer(request, by: tom, accept: true)
    assert_equal [ "accepted", tom ], [ request.reload.status, request.answered_by ]
    assert_equal "Tom", Coach::LessonDetails.new(coach, today.reload, now: now).call.dig(:reschedule, :answered_by_name)
    assert_equal t("2026-12-13 09:00"), today.reload.starts_at
    assert Notification.exists?(user: daniel, kind: "reschedule_accepted", lesson: today)
    assert_equal [ "accepted_move", "Tom Lee", "2026-12-13T09:00:00+08:00" ], told.sole.data.values_at("change", "parent_name", "new_starts_at")
  end

  test "Tom declining Daniel's request tells Lisa; Lisa answering it herself tells only Daniel" do
    request = propose(t("2026-12-13 09:00"))
    assert_raises(ArgumentError) { answer(request, by: users(:alex), accept: true) }
    answer(request, by: tom, accept: false)
    assert_equal [ "declined", tom ], [ request.reload.status, request.answered_by ]
    assert Notification.exists?(user: daniel, kind: "reschedule_declined", lesson: today)
    assert_equal "declined_move", told.sole.data["change"]

    again = propose(t("2026-12-16 07:00"))
    answer(again, by: lisa, accept: true)
    assert_equal t("2026-12-16 07:00"), today.reload.starts_at
    assert_equal 1, told.count
  end

  test "either parent takes back the other's request to move a lesson" do
    lisas = ask(lisa, t("2026-12-13 09:00"))
    assert_equal "Lisa asked to move this lesson", Student::OwnRequestCard.for(dec_19, tom, now: now).title
    assert_equal "You asked to move this lesson", Student::OwnRequestCard.for(dec_19, lisa, now: now).title
    Reschedules::TakeBack.new(lisas, by: tom, now: now).call
    assert_equal "withdrawn", lisas.reload.status
    assert_equal [ "took_back", "Tom Lee" ], told.sole.data.values_at("change", "parent_name")

    toms = ask(tom, t("2026-12-13 09:00"))
    Reschedules::TakeBack.new(toms, by: lisa, now: now).call
    assert_equal "withdrawn", toms.reload.status
    # Lisa was told that Tom asked; nothing more when she takes it back herself.
    assert_equal %w[asked_to_move took_back], told.map { _1.data["change"] }.sort
  end

  test "nobody outside the family takes a request back, and the coach's request isn't the family's to take back" do
    request = ask(lisa, t("2026-12-13 09:00"))
    assert_raises(ArgumentError) { Reschedules::TakeBack.new(request, by: users(:alex), now: now).call }
    assert_equal "waiting", request.reload.status

    coachs = propose(t("2026-12-13 09:00"))
    assert_raises(ArgumentError) { Reschedules::TakeBack.new(coachs, by: tom, now: now).call }
    assert_equal "waiting", coachs.reload.status
    assert_nil Student::OwnRequestCard.for(today, tom, now: now)
  end

  test "Tom takes back a booking Lisa asked for, and Lisa is told" do
    lesson = Requests::Book.new(lisa, coach, times: [ t("2026-12-13 09:00") ], now: now, learner_id: chloe.id).call.lessons.sole
    assert_equal [ chloe, lisa, "waiting_for_coach" ], [ lesson.learner, lesson.payer, lesson.status ]
    assert Requests::TakeBack.open?(lesson, tom)
    assert_not Requests::TakeBack.open?(lesson, users(:alex))

    Requests::TakeBack.new(tom, lesson, now: now + 1.hour).call
    assert_equal [ "cancelled", "request_withdrawn", tom, false ],
                 [ lesson.reload.status, lesson.cancellation.reason, lesson.cancellation.cancelled_by, lesson.cancellation.charged? ]
    assert_equal [ "took_back", "Tom Lee", "2026-12-13T09:00:00+08:00" ], told.sole.data.values_at("change", "parent_name", "starts_at")
  end

  test "a lesson Tom books for Chloe is his to pay for, and Lisa sees it" do
    lesson = Requests::Book.new(tom, coach, times: [ t("2026-12-13 09:00") ], now: now, learner_id: chloe.id).call.lessons.sole
    assert_equal [ chloe, tom ], [ lesson.learner, lesson.payer ]
    assert_includes Family.lessons(lisa), lesson
    assert_equal tom, Family.payer_for(lisa, lesson)
  end

  test "Tom gives up the place in a group class that Lisa took for Chloe; the coach is told who pays" do
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 },
                        { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }
    group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    GroupClasses::Join.new(group_class, lisa, now: now, child_names: [ "Chloe" ]).call
    assert_equal [ "Chloe" ], GroupClasses::Page.new(group_class, tom, now: now).my_learners.map(&:name)
    assert_empty GroupClasses::Page.new(group_class, users(:alex), now: now).my_learners

    GroupClasses::Leave.new(group_class, tom, learner_id: chloe.id, scope: "this_class", now: now).call
    assert_empty group_class.places.confirmed
    assert_equal [ "Chloe", "Lisa Moh" ], Notification.where(user: daniel, kind: "class_left").sole.data.values_at("learner_name", "payer_name")
  end

  # "Tan" is the family name of both, so "Tan's lesson" could be either's.
  test "a parent of children who share a first word reads their whole names, in notices, pages and the calendar" do
    chloe.update!(name: "Tan Wei Ming")
    assert_equal [ "Tan", "Tan" ], [ lisa, tom ].map { Family.first_name("Tan Wei Ming", _1) }
    wei_ling = Learner.create!(name: "Tan Wei Ling", birth_year: 2016)
    GuardianLink.create!(parent: lisa, learner: wei_ling)
    assert_equal [ "Tan Wei Ming", "Tan Wei Ling", "Tan" ],
                 [ Family.first_name("Tan Wei Ming", lisa), Family.first_name("Tan Wei Ling", lisa), Family.first_name("Tan Wei Ming", tom) ]

    dec_19.update!(title: nil)
    travel_to now
    notice = Push::Words.for(Notify.record(user: lisa, kind: "booking_accepted", lesson: dec_19))
    assert_equal "Tan Wei Ming's lesson is booked", notice.title
    assert_equal "Tan Wei Ming's", Emails.whose(chloe, lisa)
    assert_match(/\ATan Wei Ming's Saturday 11:00 am lessons with Daniel stop/, Student::CancelPage.new(dec_19, scope: "all_later", now: now, user: lisa).intro_lines.first)
    drafts = GoogleCalendar::StudentEvents.new(lisa, from: now, to: now + 2.weeks).call.values
    assert_includes drafts.map(&:summary), "[HiCoach] Tan Wei Ming's Tennis Lesson with Daniel"
  end

  # The parent is called Tan too.
  test "a child whose first word is the parent's own is named in full" do
    lisa.update!(name: "Tan Mei Hua")
    chloe.update!(name: "Tan Wei Ming")
    assert_equal "Tan Wei Ming", Family.first_name("Tan Wei Ming", lisa)
  end

  test "a child with exactly the parent's name is never called you" do
    [ lisa, lisa_as_student = Learner.create!(user: lisa, name: "Lisa"), chloe ].each { _1.update!(name: "Aisha") }
    travel_to now
    assert_equal [ "Aisha's", "your" ], [ Emails.whose(chloe, lisa), Emails.whose(lisa_as_student, lisa) ]
    assert_equal "Aisha's lesson is booked", Push::Words.for(Notify.record(user: lisa, kind: "booking_accepted", lesson: dec_19)).title
    # A notice that kept only the name could be about either.
    assert_not Family.own_name?("Aisha", lisa)
    chloe.update!(name: "Chloe")
    assert Family.own_name?("Aisha", lisa)
  end
end
