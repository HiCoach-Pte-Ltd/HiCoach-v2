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

  test "declined, and no answer in time" do
    mails = emails { Requests::DeclineBooking.new(coach, lessons(:james_wu_request), now: Time.current).call }
    assert_equal [ "Lesson not booked" ], mails.map(&:subject)
    assert_includes words(mails.first), "Daniel couldn't take your lesson on Tue 15 Dec, 6:00 pm. Nothing is charged."

    travel_to t("2026-12-15 17:59")
    mails = emails(to: users(:priya)) { Requests::Lapse.new(now: Time.current).call }
    assert_equal [ "Lesson not booked" ], mails.map(&:subject)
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
    assert_equal [ "Lesson moved" ], mails.map(&:subject)
    assert_includes words(mails.first), "Daniel accepted the new time for your lesson: Mon 21 Dec, 10:00 am."

    assert_empty(emails(to: users(:daniel)) { ask.(users(:daniel), "2026-12-22") })
    assert Notification.exists?(kind: "reschedule_accepted", user: users(:daniel))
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
