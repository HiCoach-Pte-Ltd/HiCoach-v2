require "test_helper"

# The email to the person who booked when a coach cancels and no notice reached their phone (Joshua, 23 Dec
# 2026). Daniel cancels; Push::Fake stands in for Firebase.
class EmailsCancelledTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def ravi = users(:ravi_nair)
  def ravi_lesson = lessons(:ravi_nair_dec_14)

  setup { travel_to now }

  def cancel(lesson = ravi_lesson, scope: "this_lesson", **more)
    Lessons::CancelByCoach.new(coach, lesson, reason: "other", scope: scope, now: Time.current, **more).call
  end

  def holiday(from, to) = Holidays::Set.new(coach, starts_on: Date.iso8601(from), ends_on: Date.iso8601(to), now: Time.current).call

  # The emails sent by what the block does, to one person.
  def emails(to: ravi, &)
    was = ActionMailer::Base.deliveries.size
    perform_enqueued_jobs(only: SendEmailJob, &)
    ActionMailer::Base.deliveries.drop(was).select { _1.to == [ to.email ] }
  end

  def words(mail) = mail.text_part.body.to_s.squish

  # Sends the pushes, then runs the emails that waited for them.
  def after_the_pushes
    perform_enqueued_jobs(only: PushJob)
    travel Emails::Urgent::PUSH_WAIT
    perform_enqueued_jobs(only: UrgentEmailJob)
  end

  # A class at 8:00 am with Ravi in it.
  def make_class(day, title: "Beginners' clinic")
    CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    give_card(ravi) unless PaymentCard.exists?(user: ravi)
    params = { starts_at: "#{day}T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 3, title: title,
               rates: [ { students: 1, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 }, { students: 3, hourly_rate_cents: 5000 } ] }
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call.tap do |made|
      GroupClasses::Join.new(made, ravi, now: Time.current, myself: true).call
    end
  end

  test "no phone: the email goes at once, with the lesson, the reason and a way to it" do
    mails = emails { cancel(note: "Court closed") }

    assert_equal [ "Your lesson on Mon 14 Dec is cancelled" ], mails.map(&:subject)
    text = words(mails.first)
    assert_includes text, "Hi Ravi, Daniel cancelled your lesson on Mon 14 Dec, 7:00 pm. Nothing is charged. 1 credit refunded. Daniel's reason: Court closed"
    assert_includes text, "See the lesson: https://hicoach.app/home/lessons/#{ravi_lesson.id}"
    assert_includes mails.first.html_part.body.to_s, "https://hicoach.app/home/lessons/#{ravi_lesson.id}"
    assert_no_match(/reminders/, text)
    assert_nil mails.first["List-Unsubscribe"]
    assert Notification.find_by!(user: ravi, kind: "lesson_cancelled_by_coach").emailed_at
  end

  test "someone who stopped reminders still gets it; a made-up address doesn't" do
    ravi.update!(reminder_emails_stopped_at: now)
    assert_equal 1, emails { cancel }.size

    users(:marcus).update!(email: "sam@app-review.example")
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    assert_empty emails(to: users(:marcus)) { cancel(lesson) }
  end

  test "a phone that took the notice: no email. One that refused it, or hasn't opened HiCoach for a week: the email" do
    phone = give_phone(ravi)
    with_push do |fake|
      cancel
      after_the_pushes
      assert_equal 1, fake.sent.size
      assert_no_enqueued_emails
      assert Notification.find_by!(user: ravi, kind: "lesson_cancelled_by_coach").email_skipped_at

      fake.answer(Push::Result.failed("400 INVALID_ARGUMENT"))
      cancel(create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00")))
      assert_no_enqueued_emails
      after_the_pushes
      assert_enqueued_emails 1

      phone.update!(last_seen_at: 8.days.ago)
      cancel(create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00")))
      assert_enqueued_emails 2
    end
  end

  test "a coach with no phone is emailed when a lesson is cancelled for a missing card; the payer's email stays the reminder" do
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    mails = emails(to: coach.user) { Payments::HoldFailed.new(lesson, now: Time.current).call }

    assert_equal [ "Marcus's lesson on Mon 14 Dec is cancelled" ], mails.map(&:subject)
    assert_equal "Hi Daniel, Marcus has no card saved, so the lesson with Marcus on Mon 14 Dec, 10:00 am is cancelled. Nothing was charged.",
                 words(mails.first)[/\AHi.*?charged\./]
    assert_not_includes mails.first.html_part.body.to_s, "<a href=\"\""
    to_marcus = ActionMailer::Base.deliveries.select { _1.to == [ users(:marcus).email ] }
    assert_equal 1, to_marcus.size
    assert_match "reminders", words(to_marcus.first)
  end

  test "a student with no name yet: the subject starts with a capital" do
    learners(:marcus).update_columns(name: "New student")
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    assert_equal [ "The student's lesson on Mon 14 Dec is cancelled" ],
                 emails(to: coach.user) { Payments::HoldFailed.new(lesson, now: Time.current).call }.map(&:subject)
  end

  test "a coach whose phone took the notice isn't emailed, nor one who called the lesson off" do
    phone = give_phone(coach.user)
    make = ->(day) { create_confirmed(learner: :marcus, starts_at: t("#{day} 10:00"), ends_at: t("#{day} 11:00")) }
    with_push do
      assert_empty emails(to: coach.user) { Payments::HoldFailed.new(make.("2026-12-14"), now: Time.current).call and after_the_pushes }
      phone.update!(last_seen_at: 8.days.ago)
      assert_equal 1, emails(to: coach.user) { Payments::HoldFailed.new(make.("2026-12-15"), now: Time.current).call }.size
      assert_empty emails(to: coach.user) { Payments::HoldFailed.new(make.("2026-12-16"), now: Time.current, by: coach.user).call }
    end
  end

  test "a coach is emailed too when there was a card and the payment couldn't be held" do
    give_card(users(:marcus))
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    assert_equal 1, emails(to: coach.user) { Payments::HoldFailed.new(lesson, now: Time.current).call }.size
  end

  test "a class: the coach is emailed when the place given up was the last one, not while others are in it" do
    clinic = make_class("2026-12-19")
    give_card(users(:marcus))
    GroupClasses::Join.new(clinic, users(:marcus), now: Time.current, myself: true).call
    users(:marcus).payment_cards.each { _1.update!(status: "disabled") }
    last, first = clinic.places.confirmed.partition { _1.payer == users(:marcus) }.map(&:sole)
    assert_empty emails(to: coach.user) { GroupClasses::PlaceLost.new(first, now: Time.current).call }

    mails = emails(to: coach.user) { GroupClasses::PlaceLost.new(last, now: Time.current).call }
    assert_equal [ "Nobody is in Beginners' clinic on Sat 19 Dec now" ], mails.map(&:subject)
    assert_includes words(mails.first), "place in Beginners' clinic on Sat 19 Dec, 8:00 am is given up. Nobody else is in this class now."

    # The email waited for the mail server until somebody had joined, or the class was over.
    notice = Notification.where(user: coach.user, kind: "class_place_lost").order(:created_at).last
    travel_to(clinic.ends_at + 1.minute) { assert_nil Emails::Cancelled.message([ notice ]) }
    assert Emails::Cancelled.message([ notice ])
    clinic.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    assert_nil Emails::Cancelled.message([ notice.reload ])
  end

  test "only an old phone that nobody uses took the notice, and the one in use refused it: the email" do
    old, in_use = give_phone(ravi), give_phone(ravi)
    old.update!(last_seen_at: 8.days.ago)
    with_push do |fake|
      cancel
      notice = Notification.find_by!(user: ravi, kind: "lesson_cancelled_by_coach")
      { old => Push::Result.sent("m1"), in_use => Push::Result.failed("400 INVALID_ARGUMENT") }.each do |phone, answer|
        fake.answer(answer)
        Push.deliver(notice, phone)
      end
      assert_equal %w[failed sent], PushMessage.where(notification: notice).pluck(:outcome).sort

      travel Emails::Urgent::PUSH_WAIT
      perform_enqueued_jobs(only: UrgentEmailJob)
      assert_enqueued_emails 1
    end
  end

  test "weekly lessons from a day on are one email that lists every one" do
    mails = emails { cancel(scope: "all_later") }

    assert_equal [ "Your weekly lessons stop from Mon 14 Dec" ], mails.map(&:subject)
    later = Lesson.where(recurring_series: ravi_lesson.recurring_series, status: "cancelled").where("starts_at > ?", ravi_lesson.starts_at).order(:starts_at)
    assert_operator later.size, :>, 1
    assert_includes words(mails.first), "Also cancelled: #{later.map { Copy.day_time(_1.starts_at) }.join('; ')}."
  end

  test "several weeks skipped at once are one email" do
    mails = emails do
      Coach::SeriesWeekSkip.new(coach, recurring_series(:ravi_mondays), dates: %w[2026-12-14 2026-12-21], now: Time.current).call
    end

    assert_equal [ "No lesson on Mon 14 Dec and Mon 21 Dec" ], mails.map(&:subject)
    assert_includes words(mails.first), "No lesson on Mon 14 Dec. Daniel skipped this week. Pick another time by"
    assert_equal 2, Notification.where(user: ravi, kind: "week_skipped").where.not(emailed_at: nil).count
  end

  test "a holiday is one email, its lessons and its classes together" do
    make_class("2026-12-15")
    mails = emails { holiday("2026-12-14", "2026-12-22") }

    assert_equal [ "Daniel is away, so lessons are cancelled" ], mails.map(&:subject)
    text = words(mails.first)
    assert_match(/Mon 14 Dec.*Mon 21 Dec/, text)
    assert_includes text, "Beginners' clinic is cancelled on Tue 15 Dec, 8:00 am."
    assert_includes text, "See your lessons: https://hicoach.app/lessons"
  end

  # Takes the holiday from 14 Dec away, or gives it these dates.
  def change_holiday(**dates)
    Holidays::Change.new(coach.coach_holidays.find_by!(starts_on: "2026-12-14"), now: Time.current, **dates.transform_values { Date.iso8601(_1) }).call
  end

  test "a holiday taken away: the lesson that is back on is emailed by the same rule" do
    emails { holiday("2026-12-14", "2026-12-14") }
    travel 1.minute
    mails = emails { change_holiday }
    assert_equal [ "Daniel's holiday is off, so lessons are back on" ], mails.map(&:subject)
    assert_includes words(mails.first), "Daniel removed the holiday from Mon 14 Dec. Your lesson on Mon 14 Dec, 7:00 pm is back on."
    assert_includes words(mails.first), "See your lessons: https://hicoach.app/lessons"
    assert Notification.find_by!(user: ravi, kind: "coach_holiday_removed").emailed_at

    give_phone(ravi)
    with_push do
      holiday("2026-12-14", "2026-12-14")
      after_the_pushes
      change_holiday
      after_the_pushes
      assert_no_enqueued_emails
      assert_equal 1, Notification.where(user: ravi, kind: "coach_holiday_removed").where.not(email_skipped_at: nil).count
    end
  end

  test "a holiday made shorter: the lesson back on is emailed" do
    emails { holiday("2026-12-14", "2026-12-22") }
    travel 1.minute
    mails = emails { change_holiday(starts_on: "2026-12-16", ends_on: "2026-12-22") }
    assert_equal [ "Daniel's holiday dates changed, so lessons are back on" ], mails.map(&:subject)
    assert_includes words(mails.first), "Your lesson on Mon 14 Dec, 7:00 pm is back on."
  end

  test "a holiday moved: a lesson back on and a class cancelled are one email, which says what is cancelled first" do
    make_class("2026-12-15")
    emails { holiday("2026-12-14", "2026-12-14") }
    travel 1.minute
    mails = emails { change_holiday(starts_on: "2026-12-15", ends_on: "2026-12-15") }
    assert_equal [ "Daniel is away, so lessons are cancelled" ], mails.map(&:subject)
    assert_includes words(mails.first), "Your lesson on Mon 14 Dec, 7:00 pm is back on."
    assert_includes words(mails.first), "Beginners' clinic is cancelled on Tue 15 Dec, 8:00 am."
  end

  test "a holiday taken away before anything told them of it: no email that the lesson is back on" do
    give_phone(ravi)
    with_push do |fake|
      fake.answer(Push::Result.failed("400 INVALID_ARGUMENT"))
      holiday("2026-12-14", "2026-12-14")
      change_holiday
      after_the_pushes
      assert_no_enqueued_emails
    end
  end

  test "that somebody else was told of the holiday doesn't count for them" do
    give_phone(ravi)
    with_push do |fake|
      fake.answer(Push::Result.failed("400 INVALID_ARGUMENT"))
      holiday("2026-12-14", "2026-12-14")
      own = Notification.find_by!(user: ravi, kind: "coach_holiday")
      Notification.create!(user: users(:lisa), kind: "coach_holiday", data: own.data, created_at: own.created_at, emailed_at: Time.current)
      travel 1.minute
      change_holiday
      after_the_pushes
      assert_no_enqueued_emails
    end
  end

  test "of two lessons back on, one that is cancelled before the email leaves isn't said to be on" do
    emails { holiday("2026-12-14", "2026-12-22") }
    travel 1.minute
    change_holiday
    later = Lesson.find_by!(payer: ravi, starts_at: t("2026-12-21 19:00"))
    assert_equal "confirmed", later.status
    later.update_columns(status: "cancelled")
    text = words(emails { perform_enqueued_jobs(only: SendEmailJob) }.sole)
    assert_includes text, "Your lesson on Mon 14 Dec, 7:00 pm is back on."
    assert_no_match(/21 Dec/, text)
  end

  # The night trial of 24 Dec 2026: a student without the app wasn't told by anyone that the lesson is cancelled.
  test "a holiday taken away while the email waited: a lesson that stays cancelled is still told, one that is back isn't" do
    once = Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: lessons(:ravi_nair_dec_14).learner, payer: ravi, status: "confirmed",
                          starts_at: t("2026-12-15 09:00"), ends_at: t("2026-12-15 10:00"), created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    holiday("2026-12-14", "2026-12-15")
    Holidays::Change.new(coach.coach_holidays.find_by!(starts_on: "2026-12-14"), now: Time.current).call
    assert_equal %w[cancelled confirmed], [ once, lessons(:ravi_nair_dec_14) ].map { _1.reload.status }

    mail = emails { perform_enqueued_jobs(only: SendEmailJob) }.sole
    assert_equal "A lesson with Daniel is cancelled", mail.subject
    assert_includes words(mail), "Your lesson on Tue 15 Dec, 9:00 am is cancelled. Nothing is charged."
    assert_no_match(/Mon 14 Dec|away/, words(mail))
  end

  test "a holiday made shorter while the email waited: only the lessons that stay cancelled are told" do
    once = Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: lessons(:ravi_nair_dec_14).learner, payer: ravi, status: "confirmed",
                          starts_at: t("2026-12-15 09:00"), ends_at: t("2026-12-15 10:00"), created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    holiday("2026-12-14", "2026-12-15")
    Holidays::Change.new(coach.coach_holidays.find_by!(starts_on: "2026-12-14"), starts_on: Date.new(2026, 12, 15), ends_on: Date.new(2026, 12, 15), now: Time.current).call
    assert_equal %w[cancelled confirmed], [ once, lessons(:ravi_nair_dec_14) ].map { _1.reload.status }
    mail = emails { perform_enqueued_jobs(only: SendEmailJob) }.sole
    assert_includes words(mail), "Your lesson on Tue 15 Dec, 9:00 am is cancelled."
    assert_no_match(/Mon 14 Dec/, words(mail))
  end

  test "a holiday made shorter while the email waited: a week whose lesson isn't made yet and is back on isn't told as cancelled" do
    shorten = ->(to) { Holidays::Change.new(coach.coach_holidays.find_by!(starts_on: "2027-02-01"), starts_on: Date.new(2027, 2, 1), ends_on: Date.iso8601(to), now: Time.current).call }
    holiday("2027-02-01", "2027-02-16")
    assert_empty Lesson.where(payer: ravi, starts_at: t("2027-02-01 00:00")..)
    in_the_app = "Daniel is away Mon 1 – Tue 16 Feb. Cancelled Mon 1 Feb, Mon 8 Feb, and Mon 15 Feb. Nothing is charged. Lessons resume Mon 22 Feb."
    assert_equal in_the_app, Notification.find_by!(user: ravi, kind: "coach_holiday").body
    shorten["2027-02-09"]
    text = words(emails { perform_enqueued_jobs(only: SendEmailJob) }.sole)
    assert_includes text, "Your lessons on Mon 1 Feb and Mon 8 Feb are cancelled. Nothing is charged."
    assert_no_match(/15 Feb/, text)
  end

  test "a holiday that starts later while the email waited: the lessons made are back on, and the weeks not made yet that stay off are told" do
    CoachHoliday.where(coach_profile: coach).find_each { Holidays::Change.new(_1, now: Time.current).call }
    holiday("2026-12-21", "2027-01-26")
    off = Lesson.where(payer: ravi, status: "cancelled")
    assert off.exists?
    assert_empty off.where(starts_at: t("2027-01-18 00:00")..), "these weeks have no lesson yet"
    Holidays::Change.new(coach.coach_holidays.find_by!(starts_on: "2026-12-21"), starts_on: Date.new(2027, 1, 16), ends_on: Date.new(2027, 1, 26), now: Time.current).call
    assert_not off.reload.exists?
    mail = emails { perform_enqueued_jobs(only: SendEmailJob) }.sole
    assert_equal "Lessons with Daniel are cancelled", mail.subject
    assert_includes words(mail), "Hi Ravi, Your lessons on Mon 18 Jan and Mon 25 Jan are cancelled. Nothing is charged. See your lessons"
  end

  test "a class a holiday took is still told when the holiday was taken away while the email waited" do
    make_class("2026-12-15")
    holiday("2026-12-14", "2026-12-15")
    Holidays::Change.new(coach.coach_holidays.find_by!(starts_on: "2026-12-14"), now: Time.current).call
    mail = emails { perform_enqueued_jobs(only: SendEmailJob) }.sole
    assert_equal "A class with Daniel is cancelled", mail.subject
    assert_includes words(mail), "Beginners' clinic is cancelled on Tue 15 Dec, 8:00 am."
  end

  test "a holiday taken away, and a lesson that was back on cancelled before the email left: it counts only what is on" do
    emails { holiday("2026-12-14", "2026-12-22") }
    travel 1.minute
    change_holiday
    first, second = Lesson.where(payer: ravi, status: "confirmed", starts_at: t("2026-12-14 00:00")..t("2026-12-22 00:00")).order(:starts_at).to_a
    cancel(second)
    mail = emails { perform_enqueued_jobs(only: SendEmailJob) }.find { _1.subject.include?("holiday is off") }
    assert_includes words(mail), "Your lesson on Mon 14 Dec, 7:00 pm is back on. Your 1 h of credit pays for it."

    notice = Notification.find_by!(user: ravi, kind: "coach_holiday_removed")
    cancel(first)
    assert_nil Emails::Cancelled.message([ notice ]), "none of them is on"
  end

  test "a holiday that takes none of someone's lessons, and weeks skipped for another reason, send nothing" do
    data = { date: "2026-12-21", starts_at: "2026-12-21T19:00:00+08:00", ends_at: "2026-12-21T20:00:00+08:00", reason: "taken", usual_date: "2026-12-21" }
    assert_empty emails { Notify.record(user: ravi, kind: "week_skipped", series: recurring_series(:ravi_mondays), data: data) }
    assert_empty(emails { holiday("2026-12-16", "2026-12-16") })
  end

  test "a class the coach cancelled is emailed" do
    made = make_class("2026-12-16")
    mails = emails { GroupClasses::Cancel.new(coach, made, scope: "this_class", reason: "other", now: Time.current).call }
    assert_equal [ "Beginners' clinic is cancelled on Wed 16 Dec" ], mails.map(&:subject)
    assert_includes words(mails.first), "See the class: #{made.url}"

    # One week of a weekly class: the button names that week, so the page says it is cancelled. All of it: the class's link.
    weekly = GroupClasses::Create.new(coach, ActionController::Parameters.new(
      starts_at: "2026-12-18T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang", capacity: 2, min_students: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ]
    ), now: Time.current).call
    payer = made.places.sole.payer
    GroupClasses::Join.new(weekly, payer, now: Time.current, child_names: [ "Ravi" ], child_birth_years: [ "2015" ]).call
    mails = emails { GroupClasses::Cancel.new(coach, weekly, scope: "this_class", reason: "other", now: Time.current).call }
    assert_includes words(mails.first), "See the class: #{weekly.url}?week=2026-12-18"
    later = weekly.group_class_series.group_classes.order(:starts_at).second
    mails = emails { GroupClasses::Cancel.new(coach, later, scope: "all_later", reason: "other", now: Time.current).call }
    assert_no_match(/week=/, words(mails.first))
  end

  test "a class that closed because too few joined, or because the student who started it left, is emailed; one HiCoach closed isn't" do
    few = make_class("2026-12-16")
    few.update!(min_students: 2)
    mails = emails { GroupClasses::Close.call([ few ], reason: "too_few", now: Time.current) }
    assert_equal [ "Beginners' clinic is cancelled on Wed 16 Dec" ], mails.map(&:subject)
    assert_includes words(mails.first), "by 8 pm the night before. Nobody is charged."
    assert_includes words(mails.first), "See the class: #{few.url}"

    started = make_class("2026-12-17")
    started.update!(started_by: learners(:marcus))
    mails = emails { GroupClasses::Close.call([ started ], reason: "starter", now: Time.current) }
    assert_equal [ "Beginners' clinic is cancelled on Thu 17 Dec" ], mails.map(&:subject)
    assert_includes words(mails.first), "Marcus, who started the class, cancelled it. You pay nothing."

    closed = make_class("2026-12-18")
    assert_empty(emails { GroupClasses::Close.call([ closed ], reason: SwitchedOff::REASON, now: Time.current) })
  end

  test "an email that never reached the queue goes later, once" do
    failing = ->(*) { raise "the queue is down" }
    CancelledMailer.stub(:cancelled, failing) { cancel }
    assert_equal "cancelled", ravi_lesson.reload.status

    travel Emails::Missed::AFTER
    mails = emails { 2.times { Emails::Missed.new(now: Time.current).call } }
    assert_equal 1, mails.size
  end
end
