require "test_helper"

# The data retention policy's daily deletions (docs/data-retention.md, approved by Joshua, 11 Dec 2026).
class RetentionTest < ActiveSupport::TestCase
  def daniel = users(:daniel)
  def lisa = users(:lisa)
  def now = t("2026-12-12 08:45")

  def notice(at) = Notification.create!(user: daniel, kind: "rain_before_lesson", created_at: at)

  def push(at, **about)
    PushMessage.create!(user: daniel, kind: "rain_before_lesson", title: "Rain", body: "Before your lesson.", address: "/lessons/1",
                        alarm: false, outcome: "sent", created_at: at, **about)
  end

  def chat(last_message_at)
    Conversation.create!(coach_profile: coach_profiles(:daniel), person: lisa, last_message_at:)
  end

  def chat_message(conversation, at)
    Message.create!(conversation:, sent_by: "student", sender: lisa, body: "Can we move Tuesday?", created_at: at)
  end

  test "notices and push records go after 90 days, with the push records of the notices that go" do
    old = notice(now - 91.days)
    kept = notice(now - 89.days)
    old_push = push(now - 91.days, notification: kept)
    with_old_notice = push(now - 10.days, notification: old)
    kept_push = push(now - 89.days, notification: kept)

    cleared = Retention.clear_old!(now:)

    assert_equal [ kept.id ], Notification.where(id: [ old, kept ]).pluck(:id)
    assert_equal [ kept_push.id ], PushMessage.where(id: [ old_push, with_old_notice, kept_push ]).pluck(:id)
    assert_equal [ 1, 1 ], [ cleared.notices, cleared.pushes ]
  end

  test "chat text goes 2 years after each message; a chat's reports once its last message is 2 years old; the chat and its block stay" do
    quiet = chat(now - 2.years - 1.day)
    quiet.update!(blocked_by_coach_at: now - 3.years)
    gone = chat_message(quiet, now - 2.years - 1.day)
    report = ChatReport.create!(conversation: quiet, reporter: lisa, reported_by: "student", reason: "Rude replies")

    other = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:priya), last_message_at: now - 1.day)
    older = Message.create!(conversation: other, sent_by: "student", sender: users(:priya), body: "Hello", created_at: now - 2.years - 1.day)
    recent = Message.create!(conversation: other, sent_by: "student", sender: users(:priya), body: "Still there?", created_at: now - 1.day)
    live_report = ChatReport.create!(conversation: other, reporter: users(:priya), reported_by: "student", reason: "No reply")
    pushed = push(now - 10.days, message: recent)

    cleared = Retention.clear_old!(now:)

    assert_equal [ recent.id ], Message.where(id: [ gone, older, recent ]).pluck(:id)
    assert_equal [ live_report.id ], ChatReport.where(id: [ report, live_report ]).pluck(:id)
    assert quiet.reload.blocked_by_coach_at, "taking the block away would let the blocked person write again"
    assert PushMessage.exists?(pushed.id)
    assert_equal [ 2, 1 ], [ cleared.messages, cleared.chat_reports ]
  end

  test "the security log goes after 1 year" do
    old, kept = [ 1.year + 1.day, 1.year - 1.day ].map do |ago|
      SecurityEvent.create!(user: daniel, kind: "sign_in", way: "google", place: "app", created_at: now - ago)
    end

    assert_equal 1, Retention.clear_old!(now:).sign_ins
    assert_equal [ kept.id ], SecurityEvent.where(id: [ old, kept ]).pluck(:id)
  end

  test "the job runs it, and each run is logged with what went" do
    notice(Time.current - 100.days)
    lines = []
    logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(StringIO.new).tap { |l| l.formatter = ->(_, _, _, msg) { lines << msg } }
    ClearOldRecordsJob.perform_now
    assert_equal [ "Retention: deleted 1 notices, 0 pushes, 0 messages, 0 chat_reports, 0 sign_ins",
                   "Retention: emailed 0 inactive accounts and closed 0" ], lines.grep(/Retention/)
  ensure
    Rails.logger = logger
  end
end
