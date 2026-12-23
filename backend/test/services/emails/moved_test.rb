require "test_helper"

# The email to a student when a lesson they booked gets another place or time, or the coach asks to move it, and no
# notice reached their phone (question Q67). Ravi has Daniel's lesson on Mon 14 Dec 2026, 7:00 pm. Push::Fake stands in for Firebase.
class EmailsMovedTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def coach = coach_profiles(:daniel)
  def ravi = users(:ravi_nair)
  def lesson = lessons(:ravi_nair_dec_14)

  setup { travel_to t("2026-12-12 08:45") }

  def place(name, scope: "this_lesson", **more)
    Lessons::EditDetails.new(coach, lesson.reload, ActionController::Parameters.new(location_name: name, scope: scope, **more), now: Time.current).call
  end

  def ask(**more)
    Reschedules::Propose.new(coach, lesson, now: Time.current, **{ starts_at: t("2026-12-16 07:00") }.merge(more)).call
  end

  # The emails sent by what the block does, to anyone.
  def emails(&)
    was = ActionMailer::Base.deliveries.size
    perform_enqueued_jobs(only: SendEmailJob, &)
    ActionMailer::Base.deliveries.drop(was)
  end

  def words(mail) = mail.text_part.body.to_s.squish
  def button(about = lesson) = "See the lesson: https://hicoach.app/home/lessons/#{about.id}"

  # Sends the pushes, then runs the emails that waited for them.
  def after_the_pushes
    perform_enqueued_jobs(only: PushJob)
    travel Emails::Urgent::PUSH_WAIT
    perform_enqueued_jobs(only: UrgentEmailJob)
  end

  test "the coach gives the lesson another place: the student is emailed where, also with reminders stopped" do
    ravi.update!(reminder_emails_stopped_at: Time.current)
    mail = emails { place("Kallang Tennis Centre", location_detail: "Court 3") }.sole

    assert_equal [ [ ravi.email ], "Lesson place changed" ], [ mail.to, mail.subject ]
    assert_match(/Hi Ravi, Daniel (set|changed) the place of your lesson on Mon 14 Dec, 7:00 pm: it is now at Kallang Tennis Centre · Court 3\./, words(mail))
    assert_includes words(mail), button
    assert_no_match(/reminders/, words(mail))
    assert_nil mail["List-Unsubscribe"]
  end

  test "a new place for every later week is one email; a new title is none" do
    assert_empty(emails { Lessons::EditDetails.new(coach, lesson, ActionController::Parameters.new(title: "Serve"), now: Time.current).call })
    assert_match(/and \d+ later lessons: they are now at Kallang/, words(emails { place("Kallang", scope: "all_later") }.sole))
  end

  test "a new place that changes the distance charge says both" do
    mail = emails do
      Notify.record(user: ravi, kind: "distance_charge_changed", lesson: lesson, data: { starts_at: lesson.starts_at.iso8601, lessons: 1, old_cents: 0, new_cents: 1000,
                                                                                         coach_name: "Daniel Reyes", location_name: "Kallang" })
    end.sole
    assert_includes words(mail), "Daniel changed the place of your lesson on Mon 14 Dec, 7:00 pm to Kallang, so the distance charge is now S$10 a lesson."
  end

  test "HiCoach's staff move a lesson: the student is emailed, the coach isn't" do
    single = create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    mail = emails { Admin::ChangeLesson.call(single, by: users(:nina), now: Time.current, reason: "Both agreed", starts_at: t("2026-12-17 10:00")) }.sole
    assert_equal [ [ ravi.email ], "Lesson changed by HiCoach" ], [ mail.to, mail.subject ]
    assert_includes words(mail), "HiCoach changed your lesson on Wed 16 Dec, 10:00 am: it is now on Thu 17 Dec, 10:00 am."
    assert_includes words(mail), button(single)
  end

  test "the coach asks to move the lesson: the student is emailed, with what happens without an answer" do
    mail = emails { ask }.sole
    assert_equal "Daniel asked to move a lesson", mail.subject
    stays = Student::RequestCard.for(lesson, ravi, now: Time.current).stays_line
    assert_match(/\AIf you don't answer by Mon 14 Dec, 7:00 pm, the lesson stays at Mon 14 Dec, 7:00 pm\.\z/, stays)
    assert_includes words(mail), "Daniel asked to move your lesson on Mon 14 Dec, 7:00 pm to Wed 16 Dec, 7:00 am. #{stays} #{button}"
  end

  test "a phone that took the notice: no email. One that didn't: the email 5 minutes later, and none once it has no use" do
    give_phone(ravi)
    with_push do |fake|
      place("Kallang")
      assert_empty(emails { after_the_pushes })

      fake.answer(*Array.new(4) { Push::Result.failed("400 INVALID_ARGUMENT") })
      place("Bishan")
      assert_equal [ "Lesson place changed" ], emails { after_the_pushes }.map(&:subject)

      # Taken back, and the lesson cancelled, before the email is due: only the cancellation is news.
      ask.update!(status: "withdrawn")
      assert_empty(emails { after_the_pushes })
      place("Yishun")
      Lessons::CancelByCoach.new(coach, lesson.reload, reason: "other", scope: "this_lesson", now: Time.current).call
      assert_equal [ "Your lesson on Mon 14 Dec is cancelled" ], emails { after_the_pushes }.map(&:subject)
    end
  end
end
