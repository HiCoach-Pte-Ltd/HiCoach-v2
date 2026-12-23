require "test_helper"

# A push that a stop of the jobs made late, or that the jobs make as they catch up, wakes nobody (spec, "Slice 8's
# choices"): it waits until 8 am unless it is about something in the next 12 hours.
class Push::NightTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def daniel = users(:daniel)
  def lisa = users(:lisa)

  setup do
    travel_to t("2026-12-14 17:00")
    @phones = [ daniel, lisa ].to_h { [ _1.id, give_phone(_1) ] }
  end

  def lesson(starts_at = "2026-12-18 09:00")
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour)
  end

  # Tells Lisa at 5 pm, runs the jobs at each of these times, and answers with when her phone rang.
  def rang(*at, tell: -> { Notify.record(user: lisa, kind: "lesson_cancelled_by_coach", lesson: lesson) }, back: false)
    travel_to t("2026-12-14 17:00")
    clear_enqueued_jobs
    with_push do |fake|
      tell.call unless back
      at.filter_map do |time|
        travel_to t(time)
        JobsHealth.stub(:just_back?, back && time == at.first) do
          tell.call if back && time == at.first
          before = fake.sent.size
          perform_enqueued_jobs(only: [ PushJob, ChatPushJob ], at: Time.current)
          time if fake.sent.size > before
        end
      end
    end
  end

  test "late at night it waits until 8 am, and by day it goes when the jobs are back" do
    { "2026-12-14 21:59" => "2026-12-14 21:59", "2026-12-14 22:00" => "2026-12-15 08:00", "2026-12-15 03:00" => "2026-12-15 08:00",
      "2026-12-15 07:59" => "2026-12-15 08:00", "2026-12-15 08:00" => "2026-12-15 08:00" }.each do |back_at, rings_at|
      assert_equal [ rings_at ], rang(*[ back_at, "2026-12-15 07:59", "2026-12-15 08:00" ].uniq.select { t(_1) >= t(back_at) }), "back at #{back_at}"
    end
  end

  test "one that isn't late goes at once at night, as before" do
    tell = lambda do
      travel_to t("2026-12-15 02:50")
      Notify.record(user: lisa, kind: "lesson_cancelled_by_coach", lesson: lesson)
    end
    assert_equal [ "2026-12-15 03:00" ], rang("2026-12-15 03:00", "2026-12-15 08:00", tell: tell)
  end

  test "what the jobs only find as they catch up waits too" do
    assert_equal [ "2026-12-15 08:00" ], rang("2026-12-15 03:00", "2026-12-15 08:00", back: true)
  end

  test "a lesson in the next 12 hours goes at once, and one a minute later waits" do
    { "2026-12-15 15:00" => "2026-12-15 03:00", "2026-12-15 15:01" => "2026-12-15 08:00" }.each do |starts_at, rings_at|
      tell = -> { Notify.record(user: lisa, kind: "lesson_cancelled_by_coach", lesson: lesson(starts_at)) }
      assert_equal [ rings_at ], rang("2026-12-15 03:00", "2026-12-15 08:00", tell: tell), starts_at
      Lesson.where(payer: lisa).update_all(status: "cancelled")
    end
  end

  test "anything the notice names in the next 12 hours counts: a time to answer by, the lesson's old time, a class, a holiday's day" do
    later = lesson
    { "lesson_needs_approval" => { approve_by: t("2026-12-15 07:00").iso8601, amount_cents: 8000 },
      "lesson_card_missing" => { add_by: t("2026-12-15 09:00").iso8601, amount_cents: 8000 },
      "class_place_open" => { starts_at: t("2026-12-15 07:00").iso8601 },
      "student_holiday_set" => { lessons: [ { starts_at: t("2026-12-15 07:00").iso8601 } ] },
      "coach_holiday" => { skipped_dates: [ "2026-12-15" ] } }.each do |kind, data|
      soon = t("2026-12-15 03:00")..t("2026-12-15 15:00")
      far = data.to_json.gsub("2026-12-15", "2026-12-17").then { JSON.parse(_1) }
      assert Push::Night.names?(Notification.new(user: lisa, kind: kind, lesson: later, data: data), soon), kind
      assert_not Push::Night.names?(Notification.new(user: lisa, kind: kind, lesson: later, data: far), soon), kind
    end
  end

  test "a push that would expire before 8 am goes in the night, and one that expires after it waits" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: lisa)
    { "2026-12-14 08:00" => "2026-12-15 03:00", "2026-12-14 08:01" => "2026-12-15 08:00" }.each do |made_at, rings_at|
      { "notice" => -> { Notify.record(user: lisa, kind: "lesson_cancelled_by_coach", lesson: lesson) },
        "chat message" => -> { Chat::Post.new(chat, sender: daniel, as: "coach", text: "Bring water.").call } }.each do |what, made|
        tell = lambda do
          travel_to t(made_at)
          made.call
        end
        assert_equal [ rings_at ], rang("2026-12-15 03:00", "2026-12-15 08:00", tell: tell), "#{what} of #{made_at}"
      end
      Lesson.where(payer: lisa).update_all(status: "cancelled")
    end
  end

  test "a payment to approve by 7 am is asked for in the night; by 8 am it would be too late to ask" do
    tell = -> { Notify.record(user: lisa, kind: "lesson_needs_approval", lesson: lesson("2026-12-16 07:00"), data: { approve_by: t("2026-12-15 07:00").iso8601, amount_cents: 8000 }) }
    assert_equal [ "2026-12-15 03:00" ], rang("2026-12-15 03:00", "2026-12-15 08:00", tell: tell)
  end

  test "a late chat message waits too, isn't sent once it was read, and goes at once when the two meet in the next 12 hours" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: lisa)
    tell = -> { Chat::Post.new(chat, sender: daniel, as: "coach", text: "Bring water.").call }
    assert_equal [ "2026-12-15 08:00" ], rang("2026-12-15 03:00", "2026-12-15 08:00", tell: tell)

    booked = lesson("2026-12-15 09:00")
    assert_equal [ "2026-12-15 03:00" ], rang("2026-12-15 03:00", "2026-12-15 08:00", tell: tell)

    booked.update!(status: "cancelled")
    travel_to t("2026-12-14 17:00")
    clear_enqueued_jobs
    with_push do |fake|
      tell.call
      travel_to t("2026-12-15 03:00")
      perform_enqueued_jobs(only: ChatPushJob, at: Time.current)
      chat.update!(person_read_at: t("2026-12-15 07:00"))
      travel_to t("2026-12-15 08:00")
      perform_enqueued_jobs(only: ChatPushJob, at: Time.current)
      assert_empty fake.sent
    end
  end
end
