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

  test "a visit to a coach's booking page goes after 2 years" do
    old, kept = [ now - 2.years - 1.day, now - 2.years + 1.day ].map do |at|
      BookingPageView.create!(coach_profile: coach_profiles(:daniel), visitor: SecureRandom.uuid, viewed_at: at)
    end

    assert_equal 1, Retention.clear_old!(now:).page_visits
    assert_equal [ kept.id ], BookingPageView.where(id: [ old, kept ]).pluck(:id)
  end

  test "chat text goes 2 years after each message; the chat, its block and its reports stay" do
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
    assert_equal [ report.id, live_report.id ].sort, ChatReport.where(id: [ report, live_report ]).pluck(:id).sort
    assert quiet.reload.blocked_by_coach_at, "taking the block away would let the blocked person write again"
    assert PushMessage.exists?(pushed.id)
    assert_equal 2, cleared.messages
  end

  test "reports of reviews and of coaches' profiles go 2 years after either person's account closed, not before" do
    review = Review.create!(coach_profile: coach_profiles(:daniel), author: lisa, stars: 1, words: "Rude.")
    ReviewReport.create!(review:, reporter: daniel)
    ReviewReport.create!(review:, reporter: users(:priya))
    ProfileReport.create!(coach_profile: coach_profiles(:daniel), reporter: users(:priya), reason: "Not a real photo")
    ProfileReport.create!(coach_profile: coach_profiles(:mei), reporter: lisa, reason: "Wrong price")
    left = -> { [ ReviewReport.count, ProfileReport.count ] }

    users(:priya).update_columns(closed_at: now - 2.years + 1.day)
    Retention.clear_old!(now:)
    assert_equal [ 2, 2 ], left.call

    users(:priya).update_columns(closed_at: now - 2.years - 1.day)
    assert_equal 2, Retention.clear_old!(now:).other_reports
    assert_equal [ 1, 1 ], left.call

    lisa.update_columns(closed_at: now - 2.years - 1.day)
    Retention.clear_old!(now:)
    assert_equal [ 0, 0 ], left.call, "the review's author, and the reporter of the profile"
    assert Review.exists?(review.id)
  end

  test "a chat's reports and blocks go 2 years after the coach's or the student's account closed, not before" do
    with_daniel, with_mei = %i[daniel mei].map do |coach|
      Conversation.where(coach_profile: coach_profiles(coach), person: users(:priya)).first_or_create!(last_message_at: now)
    end
    reports = [ with_daniel, with_mei ].map do |conversation|
      conversation.update!(blocked_by_coach_at: now - 3.years, blocked_by_person_at: now - 3.years)
      ChatReport.create!(conversation:, reporter: users(:priya), reported_by: "student", reason: "Rude replies")
    end
    left = -> { [ ChatReport.where(id: reports).order(:created_at).pluck(:conversation_id), [ with_daniel, with_mei ].map { _1.reload.blocked? } ] }

    daniel.update_columns(closed_at: now - 2.years + 1.day)
    Retention.clear_old!(now:)
    assert_equal [ [ with_daniel.id, with_mei.id ], [ true, true ] ], left.call

    daniel.update_columns(closed_at: now - 2.years - 1.day)
    cleared = Retention.clear_old!(now:)
    assert_equal [ [ with_mei.id ], [ false, true ] ], left.call
    assert_equal [ 1, 1 ], [ cleared.chat_reports, cleared.chat_blocks ]

    users(:priya).update_columns(closed_at: now - 2.years - 1.day)
    Retention.clear_old!(now:)
    assert_equal [ [], [ false, false ] ], left.call
  end

  test "the security log goes after 1 year" do
    old, kept = [ 1.year + 1.day, 1.year - 1.day ].map do |ago|
      SecurityEvent.create!(user: daniel, kind: "sign_in", way: "google", place: "app", created_at: now - ago)
    end

    assert_equal 1, Retention.clear_old!(now:).sign_ins
    assert_equal [ kept.id ], SecurityEvent.where(id: [ old, kept ]).pluck(:id)
  end

  test "what staff did in the panel goes after 1 year, and the staff member and the coach stay" do
    old, kept = [ 1.year + 1.day, 1.year - 1.day ].map do |ago|
      StaffAction.create!(staff: daniel, coach_profile: daniel.coach_profile, words: "Removed the photo.", created_at: now - ago)
    end

    assert_no_difference([ "User.count", "CoachProfile.count" ]) { assert_equal 1, Retention.clear_old!(now:).staff_actions }
    assert_equal [ kept.id ], StaffAction.where(id: [ old, kept ]).pluck(:id)
  end

  test "the record of a changed sign-in email stays until Joshua says how long, and then goes after that" do
    old, kept = [ 3.years, 1.year ].map { |ago| EmailChange.create!(user: lisa, staff: daniel, from_email: "a@example.sg", to_email: "b@example.sg", note: "Seen.", created_at: now - ago) }
    assert_equal 0, Retention.clear_old!(now:).email_changes
    with_kept_for(2.years) { assert_equal 1, Retention.clear_old!(now:).email_changes }
    assert_equal [ kept.id ], EmailChange.where(id: [ old, kept ]).pluck(:id)
  end

  def with_kept_for(time)
    was = EmailChange::KEPT_FOR
    EmailChange.send(:remove_const, :KEPT_FOR)
    EmailChange.const_set(:KEPT_FOR, time)
    yield
  ensure
    EmailChange.send(:remove_const, :KEPT_FOR)
    EmailChange.const_set(:KEPT_FOR, was)
  end

  test "the job runs it, and each run is logged with what went" do
    notice(Time.current - 100.days)
    lines = []
    logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(StringIO.new).tap { |l| l.formatter = ->(_, _, _, msg) { lines << msg } }
    ClearOldRecordsJob.perform_now
    assert_equal [ "Retention: deleted 1 notices, 0 pushes, 0 messages, 0 chat_reports, 0 chat_blocks, 0 other_reports, 0 sign_ins, 0 staff_actions, 0 page_visits, 0 email_changes",
                   "Retention: emailed 0 inactive accounts and closed 0" ], lines.grep(/Retention/)
  ensure
    Rails.logger = logger
  end
end
