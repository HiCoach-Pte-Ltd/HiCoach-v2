require "test_helper"

# The email about what became of a request when no notice reached the student's phone (question Q27).
class EmailsAnsweredTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def james = users(:james_wu)

  setup { travel_to now }

  # The emails sent by what the block does, to one person.
  def emails(to: james, &)
    was = ActionMailer::Base.deliveries.size
    perform_enqueued_jobs(only: SendEmailJob, &)
    ActionMailer::Base.deliveries.drop(was).select { _1.to == [ to.email ] }
  end

  def words(mail) = mail.text_part.body.to_s.squish
  def accept(lesson = lessons(:james_wu_request)) = Requests::AcceptBooking.new(coach, lesson, now: Time.current).call

  test "accepted: one email with the lesson, and the one who lost the time is told to pick another" do
    james.update!(reminder_emails_stopped_at: now)
    lost = nil
    mails = emails { lost = emails(to: users(:priya)) { accept } }

    assert_equal [ "Your lesson is booked" ], mails.map(&:subject)
    assert_includes words(mails.first), "Hi James, Daniel accepted your lesson on Tue 15 Dec, 6:00 pm."
    assert_includes words(mails.first), "See the lesson: https://hicoach.app/home/lessons/#{lessons(:james_wu_request).id}"
    assert_nil mails.first["List-Unsubscribe"]
    assert_equal [ "This time has been taken" ], lost.map(&:subject)
    assert_match %r{Pick another time: https://hicoach\.app/daniel-reyes\?length=60&wanted=2026-12-15T18}, words(lost.first)
  end

  test "email back a day later: nobody reads that a lesson is booked once it is over" do
    accept
    travel_to t("2026-12-15 19:01")
    assert_empty(emails { perform_enqueued_jobs(only: SendEmailJob) })
  end

  test "declined, and no answer in time" do
    mails = emails { Requests::DeclineBooking.new(coach, lessons(:james_wu_request), now: Time.current).call }
    assert_equal [ "Lesson on Tue 15 Dec not booked" ], mails.map(&:subject)
    assert_includes words(mails.first), "Daniel couldn't take your lesson on Tue 15 Dec, 6:00 pm. Nothing is charged."

    travel_to t("2026-12-15 17:59")
    mails = emails(to: users(:priya)) { Requests::Lapse.new(now: Time.current).call }
    assert_equal [ "Lesson on Tue 15 Dec not booked" ], mails.map(&:subject)
    assert_includes words(mails.first), "Daniel didn't answer in time"
  end

  test "a weekly lesson that is declined is one email" do
    mails = emails(to: users(:sarah_koh)) { Requests::DeclineSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: Time.current).call }
    assert_equal [ "Weekly lessons not booked" ], mails.map(&:subject)
    assert_includes words(mails.first), "Pick another time: https://hicoach.app/daniel-reyes?"
  end

  test "a weekly lesson that is accepted is one email" do
    sarah = users(:sarah_koh)
    mails = emails(to: sarah) { Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: Time.current).call }
    assert_equal [ "Your weekly lesson is booked" ], mails.map(&:subject)
    first = Lesson.where(recurring_series: recurring_series(:sarah_koh_wednesdays)).order(:starts_at).first
    assert_includes words(mails.first), "See the lesson: https://hicoach.app/home/lessons/#{first.id}"
  end

  test "a phone that took the notice: no email" do
    give_phone(james)
    with_push do
      accept
      perform_enqueued_jobs(only: PushJob)
      travel Emails::Urgent::PUSH_WAIT
      perform_enqueued_jobs(only: UrgentEmailJob)
      assert_empty ActionMailer::Base.deliveries.select { _1.to == [ james.email ] }
      assert Notification.find_by!(user: james, kind: "booking_accepted").email_skipped_at
    end
  end

  test "a lesson they asked to move: the answer goes to them; the coach's own notice isn't emailed" do
    marcus = users(:marcus)
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))
    ask = ->(by, day) do
      request = lesson.reschedule_requests.create!(requested_by: by, scope: "this_lesson", status: "waiting",
                                                   new_starts_at: t("#{day} 10:00"), new_ends_at: t("#{day} 11:00"))
      Reschedules::Answer.new(request, by: by == marcus ? users(:daniel) : marcus, accept: true, now: Time.current).call
    end
    mails = emails(to: marcus) { ask.(marcus, "2026-12-21") }
    assert_equal [ "Lesson moved to Mon 21 Dec" ], mails.map(&:subject)
    assert_includes words(mails.first), "Daniel accepted the new time for your lesson: Mon 21 Dec, 10:00 am."

    assert_empty(emails(to: users(:daniel)) { ask.(users(:daniel), "2026-12-22") })
    assert Notification.exists?(kind: "reschedule_accepted", user: users(:daniel))
  end

  # A phone that didn't take the notice leaves 5 minutes in which things can change.
  def after_the_push(user, happens)
    with_push do
      give_phone(user)
      yield
      happens.call
      travel Emails::Urgent::PUSH_WAIT
      perform_enqueued_jobs(only: UrgentEmailJob)
      return emails(to: user) { nil } + emails(to: user) { perform_enqueued_jobs(only: SendEmailJob) }
    end
  end

  def marcus = users(:marcus)
  def lesson = @lesson ||= create_confirmed(learner: :marcus, starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))

  def answer(day, accept: true, by: marcus)
    request = lesson.reload.reschedule_requests.create!(requested_by: by, scope: "this_lesson", status: "waiting",
                                                        new_starts_at: t("#{day} 10:00"), new_ends_at: t("#{day} 11:00"))
    Reschedules::Answer.new(request, by: by == marcus ? users(:daniel) : marcus, accept: accept, now: Time.current).call
  end

  def staff_move(day)
    Admin::ChangeLesson.call(lesson.reload, by: User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: []), now: Time.current,
                                            reason: "Both agreed", starts_at: t("#{day} 10:00"))
  end

  # Staff's change has an email of its own (Emails::Moved): the others.
  def besides_the_change(mails)
    change, others = mails.partition { _1.subject.match?(/\ALesson on .* changed\z/) }
    assert_equal 1, change.size
    others
  end

  test "an accepted move isn't emailed once the lesson has moved again or is cancelled" do
    assert_empty besides_the_change(after_the_push(marcus, -> { staff_move("2026-12-22") }) { answer("2026-12-21") })
    assert Notification.find_by!(user: marcus, kind: "reschedule_accepted").email_skipped_at
  end

  test "an accepted move is emailed when nothing changed since, and a second one alone" do
    assert_equal [ "Lesson moved to Mon 21 Dec" ], after_the_push(marcus, -> { }) { answer("2026-12-21") }.map(&:subject)
    mails = after_the_push(marcus, -> { travel(1.minute); answer("2026-12-23") }) { answer("2026-12-22") }
    assert_equal 1, mails.size
    assert_includes words(mails.first), "Wed 23 Dec, 10:00 am"
  end

  test "a lesson that stays isn't emailed once it is cancelled or has moved after all" do
    cancel = -> { lesson.reload.update!(status: "cancelled") }
    assert_empty after_the_push(marcus, cancel) { answer("2026-12-21", accept: false) }
    lesson.update!(status: "confirmed")
    Notification.where(user: marcus).delete_all
    assert_empty after_the_push(marcus, -> { answer("2026-12-22") && Notification.where(kind: "reschedule_accepted").delete_all }) { answer("2026-12-21", accept: false) }
    lesson.reload
    assert_match(/stays on Tue 22 Dec, 10:00 am/, words(after_the_push(marcus, -> { }) { answer("2026-12-23", accept: false) }.sole))
  end

  test "a weekly lesson moved from a day on is still told when only its first lesson has moved again" do
    lisa = users(:lisa)
    first = lessons(:chloe_dec_19)
    @lesson = first
    moved = lambda do
      request = Reschedules::Propose.new(coach, first, now: Time.current, starts_at: t("2026-12-17 17:00"), scope: "all_later").call
      request.update!(requested_by: lisa)
      Reschedules::Answer.new(request, by: users(:daniel), accept: true, now: Time.current).call
    end
    said = words(besides_the_change(after_the_push(lisa, -> { staff_move("2026-12-22") }, &moved)).sole)
    assert_includes said, "Thu 17 Dec, 5:00 pm, and every later lesson with it."
    assert_includes said, "This has changed again: Chloe's first lesson is now on Tue 22 Dec, 10:00 am."
  end

  test "an ended weekly lesson isn't emailed as accepted" do
    sarah = users(:sarah_koh)
    series = recurring_series(:sarah_koh_wednesdays)
    assert_empty after_the_push(sarah, -> { series.reload.update!(status: "cancelled") }) {
      Requests::AcceptSeries.new(coach, series, now: Time.current).call }
  end

  test "a lesson the coach booked that has moved since says until when it is free to cancel now" do
    tell = lambda do
      Notify.record(user: marcus, kind: "lesson_booked_by_coach", lesson: lesson,
                    data: { starts_at: lesson.starts_at.iso8601, ends_at: lesson.ends_at.iso8601, free_until: lesson.free_to_cancel_until.iso8601 })
    end
    said = words(besides_the_change(after_the_push(marcus, -> { staff_move("2026-12-22") }, &tell)).sole)
    assert_includes said, "Tue 22 Dec, 10:00 am, paid with your credit. Free to cancel until Mon 21 Dec, 10:00 am."
  end

  test "an accepted lesson that has moved since is told at its time now" do
    tell = -> { Notify.record(user: marcus, kind: "booking_accepted", lesson: lesson, data: {}) }
    said = words(besides_the_change(after_the_push(marcus, -> { staff_move("2026-12-22") }, &tell)).sole)
    assert_includes said, "Daniel accepted your lesson on Tue 22 Dec, 10:00 am."
  end

  test "a lesson cancelled after its email is queued isn't emailed as booked" do
    %w[booking_accepted lesson_booked_by_coach].each do |kind|
      lesson.update!(status: "confirmed")
      Notify.record(user: marcus, kind: kind, lesson: lesson,
                    data: { starts_at: lesson.starts_at.iso8601, ends_at: lesson.ends_at.iso8601, free_until: lesson.free_to_cancel_until.iso8601 })
      assert Notification.find_by!(user: marcus, kind: kind).emailed_at, "#{kind} wasn't queued"
      lesson.update!(status: "cancelled")
      perform_enqueued_jobs(only: SendEmailJob)
      assert_empty ActionMailer::Base.deliveries.select { _1.to == [ marcus.email ] }, kind
    end
  end

  test "an accepted move isn't emailed either when the lesson moves after the email is queued" do
    answer("2026-12-21")
    staff_move("2026-12-22")
    perform_enqueued_jobs(only: SendEmailJob)
    assert_empty besides_the_change(ActionMailer::Base.deliveries.select { _1.to == [ marcus.email ] })
  end

  test "a lesson the coach books as confirmed, once or weekly, is one email" do
    lisa, chloe, tennis = users(:lisa), learners(:chloe), sports(:tennis)
    CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
    recurring_series(:chloe_saturdays).update_columns(status: "cancelled")
    Lesson.where(payer: lisa, status: "confirmed").update_all(status: "cancelled")
    CreditBatch.create!(payer: lisa, coach_profile: coach, sport: tennis, source: "package", minutes: 600, added_at: now, expires_on: Date.new(2030, 1, 1))
    params = { student: { learner_id: chloe.id, payer_id: lisa.id }, duration_minutes: 60, place_chosen_by: "coach",
               location_name: "Condo court, East Coast", court_booker: "student", title: "", note_for_student: "", private_note: "" }
    book = lambda do |starts_at, repeats|
      emails(to: lisa) { Lessons::BookConfirmed.new(coach, ActionController::Parameters.new(params.merge(starts_at:, repeats:)), now: Time.current).call }
    end

    once = book.call("2026-12-17T08:00:00+08:00", false)
    assert_equal [ "Chloe's lesson is booked" ], once.map(&:subject)
    assert_includes words(once.first), "Daniel booked Chloe's lesson on Thu 17 Dec, 8:00 am, paid with your credit. Free to cancel until Wed 16 Dec, 8:00 am."
    assert_match %r{See the lesson: https://hicoach\.app/home/lessons/}, words(once.first)
    assert_equal([ "Chloe's weekly lesson is booked" ], book.call("2026-12-16T08:00:00+08:00", true).map(&:subject))
  end

  test "nothing about being accepted for a weekly lesson the student accepted from a link or the coach booked" do
    series = recurring_series(:sarah_koh_wednesdays)
    data = { starts_at: "2026-12-16T19:00:00+08:00", skipped_dates: [] }
    tell = -> { Notify.record(user: users(:sarah_koh), kind: "series_accepted", series: series.reload, data: data) }
    assert_equal(1, emails(to: users(:sarah_koh)) { tell.call }.size)

    series.update!(coach_confirmed_at: now)
    assert_empty(emails(to: users(:sarah_koh)) { tell.call })
    series.update!(coach_confirmed_at: nil)
    LessonLink.create!(coach_profile: coach, recurring_series: series, code: "K7QM4XP2RD")
    assert_empty(emails(to: users(:sarah_koh)) { tell.call })
  end
end
