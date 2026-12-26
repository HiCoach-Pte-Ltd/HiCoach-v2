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

    assert_equal [ [ ravi.email ], "Place changed for Mon 14 Dec" ], [ mail.to, mail.subject ]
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
    lesson.update!(location_name: "Kallang", location_detail: nil, surcharge_cents: 1000)
    mail = emails do
      Notify.record(user: ravi, kind: "distance_charge_changed", lesson: lesson, data: { starts_at: lesson.starts_at.iso8601, lessons: 1, old_cents: 0, new_cents: 1000,
                                                                                         coach_name: "Daniel Reyes", location_name: "Kallang" })
    end.sole
    assert_includes words(mail), "Daniel changed the place of your lesson on Mon 14 Dec, 7:00 pm to Kallang, so the distance charge is now S$10 a lesson."
  end

  test "HiCoach's staff move a lesson: the student is emailed, the coach isn't" do
    single = create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    mail = emails { Admin::ChangeLesson.call(single, by: users(:nina), now: Time.current, reason: "Both agreed", starts_at: t("2026-12-17 10:00")) }.sole
    assert_equal [ [ ravi.email ], "Lesson on Wed 16 Dec changed" ], [ mail.to, mail.subject ]
    assert_includes words(mail), "HiCoach changed your lesson on Wed 16 Dec, 10:00 am: it is now on Thu 17 Dec, 10:00 am."
    assert_includes words(mail), button(single)
  end

  test "the coach asks to move the lesson: the student is emailed, with what happens without an answer" do
    mail = emails { ask }.sole
    assert_equal "Daniel asked to move a lesson", mail.subject
    stays = Student::RequestCard.for(lesson, ravi, now: Time.current).stays_line
    assert_match(/\AIf you don't answer by Mon 14 Dec, 7:00 pm, the lesson stays on Mon 14 Dec, 7:00 pm\.\z/, stays)
    assert_includes words(mail), "Daniel asked to move your lesson on Mon 14 Dec, 7:00 pm to Wed 16 Dec, 7:00 am. #{stays} #{button.sub("See the lesson", "Answer Daniel")}"
  end

  # Does the block for someone whose phone takes no notice, and gives the emails that go 5 minutes later.
  def later_emails
    give_phone(ravi)
    with_push do |fake|
      fake.answer(*Array.new(40) { Push::Result.failed("400 INVALID_ARGUMENT") })
      yield
      return emails { after_the_pushes }.map { words(_1) }
    end
  end

  # What the block queues while the mail server is down, then what goes once it is back.
  def a_day_later(at, meanwhile = nil)
    yield
    meanwhile&.call
    travel_to t(at)
    emails { perform_enqueued_jobs(only: SendEmailJob) }
  end

  test "email back a day later: nothing about a lesson that is over or off, or a request that was answered" do
    assert_equal 1, a_day_later("2026-12-13 09:45") { place("Kallang") }.size
    assert_empty a_day_later("2026-12-14 20:30") { place("Bishan") }
    travel_to t("2026-12-12 08:45")
    assert_empty a_day_later("2026-12-13 09:45", -> { lesson.reschedule_requests.sole.update!(status: "withdrawn") }) { ask }
    assert_empty a_day_later("2026-12-13 09:45", -> { lesson.reload.update_columns(status: "cancelled") }) { place("Kallang") }
  end

  def one_by_one(*steps) = steps.each { |step| step.call && travel(1.minute) }

  test "a request taken back and asked again, and a place set twice: only the last of each is emailed" do
    said = later_emails do
      one_by_one(-> { ask.update!(status: "withdrawn") }, -> { ask(starts_at: t("2026-12-16 08:00")) }, -> { place("Kallang") }, -> { place("Bishan") })
    end
    assert_equal 2, said.size
    assert_equal [ 1, 0 ], [ "to Wed 16 Dec, 8:00 am", "to Wed 16 Dec, 7:00 am" ].map { |time| said.count { _1.include?(time) } }
    assert_equal [ 1, 0 ], [ "now at Bishan", "Kallang" ].map { |name| said.count { _1.include?(name) } }
  end

  test "a place set back to what it was is said once" do
    said = later_emails { one_by_one(-> { place("Kallang") }, -> { place("Bishan") }, -> { place("Kallang") }) }
    assert_match(/it is now at Kallang\./, said.sole)
  end

  test "all later lessons to Kallang, then this one to Bishan: the first is still news, and says where this one is now" do
    said = later_emails { one_by_one(-> { place("Kallang", scope: "all_later") }, -> { place("Bishan") }) }
    first, second = said.partition { _1.include?("Kallang") }.map(&:sole)
    assert_match(/later lessons?: they are now at Kallang\. This has changed again: your lesson is now on Mon 14 Dec, 7:00 pm, at Bishan\./, first)
    assert_includes second, "it is now at Bishan."

    travel 1.hour
    again = later_emails { one_by_one(-> { place("Yishun", scope: "all_later") }, -> { place("Pasir Ris", scope: "all_later") }) }
    assert_match(/they are now at Pasir Ris\./, again.sole)
  end

  test "a new distance charge that stands is said, though the place changed again" do
    said = later_emails do
      told = { starts_at: lesson.starts_at.iso8601, lessons: 1, coach_name: "Daniel Reyes" }
      Notify.record(user: ravi, kind: "distance_charge_changed", lesson: lesson, data: { **told, old_cents: 0, new_cents: 1000, location_name: "Kallang" })
      travel 1.minute
      # As far away as Kallang, so the charge stays.
      Notify.record(user: ravi, kind: "lesson_place_changed", lesson: lesson, data: { **told, was_location_name: "Kallang", location_name: "Bishan", location_detail: "Court 3" })
      lesson.update!(location_name: "Bishan", location_detail: "Court 3", surcharge_cents: 1000)
    end
    first = said.find { _1.include?("Kallang") }
    assert_includes first, "so the distance charge is now S$10 a lesson. This has changed again: your lesson is now on Mon 14 Dec, 7:00 pm, " \
                           "at Bishan · Court 3, with a distance charge of S$10."
  end

  test "staff move a lesson, then its place: both are said. Moved twice: only the last" do
    single = create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    move = ->(day) { -> { Admin::ChangeLesson.call(single.reload, by: users(:nina), now: Time.current, reason: "Both agreed", starts_at: t("#{day} 10:00")) } }
    kallang = lambda do
      Lessons::EditDetails.new(coach, single.reload, ActionController::Parameters.new(location_name: "Kallang", scope: "this_lesson"), now: Time.current).call
    end
    said = later_emails { one_by_one(move["2026-12-17"], move["2026-12-18"], kallang) }
    assert_equal 2, said.size
    assert(said.any? { _1.include?("it is now on Fri 18 Dec, 10:00 am.") })
    assert(said.any? { _1.include?("it is now at Kallang.") })
    assert(said.none? { _1.include?("now on Thu 17 Dec") || _1.include?("changed again") })
  end

  test "a phone that took the notice: no email. One that didn't: the email 5 minutes later, and none once it has no use" do
    give_phone(ravi)
    with_push do |fake|
      place("Kallang")
      assert_empty(emails { after_the_pushes })

      fake.answer(*Array.new(4) { Push::Result.failed("400 INVALID_ARGUMENT") })
      place("Bishan")
      assert_equal [ "Place changed for Mon 14 Dec" ], emails { after_the_pushes }.map(&:subject)

      # Taken back, and the lesson cancelled, before the email is due: only the cancellation is news.
      ask.update!(status: "withdrawn")
      assert_empty(emails { after_the_pushes })
      place("Yishun")
      Lessons::CancelByCoach.new(coach, lesson.reload, reason: "other", scope: "this_lesson", now: Time.current).call
      assert_equal [ "Your lesson on Mon 14 Dec is cancelled" ], emails { after_the_pushes }.map(&:subject)
    end
  end

  test "the email about a child's lesson goes to the parents the child has as it leaves" do
    alex = users(:alex)
    chloe = lessons(:chloe_dec_19)
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), alex, now: Time.current)
    chloe.update!(location_name: "Kallang")
    [ alex, users(:lisa) ].each do |parent|
      Notify.record(user: parent, kind: "lesson_place_changed", lesson: chloe,
                    data: { starts_at: chloe.starts_at.iso8601, lessons: 1, coach_name: "Daniel Reyes", location_name: "Kallang" })
      Notify.record(user: parent, kind: "lesson_booked_by_coach", lesson: chloe,
                    data: { starts_at: chloe.starts_at.iso8601, ends_at: chloe.ends_at.iso8601, free_until: chloe.free_to_cancel_until.iso8601 })
    end
    ParentLinks.remove(users(:lisa), learners(:chloe), alex.id)
    chloe.update!(location_name: "Bishan")

    perform_enqueued_jobs(only: SendEmailJob)
    sent = ActionMailer::Base.deliveries.group_by { _1.to.sole }
    assert_equal 2, sent.fetch(users(:lisa).email).size
    assert_nil sent[alex.email]
  end
end
