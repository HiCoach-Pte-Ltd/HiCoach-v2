require "test_helper"

# The email to whoever accepts a lesson link (question Q27).
class EmailsLinkAcceptedTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)

  # A link for a new student, which anyone can accept.
  def link(**overrides)
    params = { student: { new: true }, starts_at: t("2026-12-17 10:00").iso8601, duration_minutes: 60, repeats: false,
               place_chosen_by: "coach", location_name: "Condo court, East Coast", location_detail: "Unit 12-34",
               court_booker: "student", title: "First lesson" }.merge(overrides)
    LessonLinks::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
  end

  def accept(made, user = sarah)
    LessonLinks::Confirm.new(LessonLink.find(made.id), user, now: Time.current, learner_name: user.name).call
  end

  def emails(&)
    was = ActionMailer::Base.deliveries.size
    perform_enqueued_jobs(only: SendEmailJob, &)
    ActionMailer::Base.deliveries.drop(was)
  end

  def words(mail) = mail.text_part.body.to_s.squish

  test "one email with the lesson and the way back to it, also to somebody who stopped reminders" do
    sarah.update!(reminder_emails_stopped_at: Time.current)
    made = link
    mail = emails { accept(made) }.sole

    assert_equal [ [ sarah.email ], "Your lesson is booked" ], [ mail.to, mail.subject ]
    assert_includes words(mail), "Hi Sarah, First lesson with Daniel Reyes. Daniel has been told. See you on Thu 17 Dec, 10:00 am. " \
                                 "Free to cancel until Wed 16 Dec, 10:00 am. Place: Condo court, East Coast."
    assert_includes words(mail), "See the lesson: https://hicoach.app/home/lessons/#{made.first_lesson.id}"
    assert_no_match(/12-34/, mail.to_s)
    assert_nil mail["List-Unsubscribe"]
  end

  test "a weekly lesson is one email" do
    made = link(repeats: true)
    mail = emails { accept(made) }.sole
    assert_equal "Your weekly lesson is booked", mail.subject
    assert_includes words(mail), "Your lessons are on Thursdays at 10:00 am, from Thu 17 Dec."
    assert_includes words(mail), "See the lesson: https://hicoach.app/home/lessons/#{made.first_lesson.id}"
  end

  test "a weekly lesson's email says the weeks with no lesson, as the page does" do
    made = link(repeats: true)
    create_confirmed(learner: :marcus, starts_at: t("2026-12-24 10:00"), ends_at: t("2026-12-24 11:00"))
    assert_includes words(emails { accept(made) }.sole { _1.to == [ sarah.email ] }), "from Thu 17 Dec. No lesson on Thu 24 Dec: Daniel's time was taken."
  end

  test "none with HiCoach on a phone that takes notices; one when that phone is off or long unused" do
    phone = give_phone(sarah)
    assert_empty emails { accept(link) }

    phone.update!(last_seen_at: 8.days.ago)
    assert_equal 1, emails { accept(link(starts_at: t("2026-12-17 14:00").iso8601)) }.size
    phone.update!(last_seen_at: Time.current, allows_notifications: false)
    assert_equal 1, emails { accept(link(starts_at: t("2026-12-17 16:00").iso8601)) }.size
  end

  test "none when it isn't booked any more as the email leaves" do
    made = link
    accept(made)
    made.first_lesson.reload.update!(status: "cancelled")
    was = ActionMailer::Base.deliveries.size
    perform_enqueued_jobs(only: SendEmailJob)
    assert_equal was, ActionMailer::Base.deliveries.size
  end

  test "a time taken meanwhile books nothing and emails nothing" do
    made = link
    create_confirmed(learner: :marcus, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
    assert_empty emails { assert_equal :taken, accept(made).status }.select { _1.to == [ sarah.email ] }
  end

  test "an email that can't be queued doesn't stop the booking" do
    made = link
    LinkAcceptedMailer.stub(:accepted, ->(*) { raise "queue down" }) { assert_equal :confirmed, accept(made).status }
    assert_equal "confirmed", made.first_lesson.reload.status
  end
end
