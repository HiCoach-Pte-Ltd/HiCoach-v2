require "test_helper"

# A new chat message pushed to the other side of the chat (slice 8, piece 5b): who gets it, what it says,
# the chat open on screen, the push log, and the v1 import. Push::Fake stands in for Firebase.
class Push::ChatTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  NOW = "2026-12-12 08:45".freeze

  setup do
    @daniel = users(:daniel)
    # Lisa books for her daughter Chloe: the chat is hers.
    @lisa = users(:lisa)
    @staff = User.create!(email: "sam@hicoach.app", name: "Sam Staff")
    @chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: @lisa)
  end

  def say(as, text = "Can we start at 9:30 instead?", at: NOW, **options)
    sender = { "coach" => @daniel, "student" => @lisa, "staff" => @staff }.fetch(as)
    travel_to(t(at)) { Chat::Post.new(@chat, sender: sender, as: as, text: text, **options).call }
  end

  # Each push the fake sent: whose phone, and the message.
  def sent(fake) = fake.sent.map { |device, message| [ device.user_id, message ] }

  test "a student's message goes to the coach's phones, not to the student's" do
    iphone = give_phone(@daniel, platform: "ios")
    android = give_phone(@daniel, platform: "android")
    give_phone(@lisa)

    with_push do |fake|
      perform_enqueued_jobs { say("student") }

      assert_equal [ iphone.id, android.id ].sort, fake.sent.map { _1.first.id }.sort
      message = fake.sent.first.last
      assert_equal [ "chat_message", "Lisa Moh", "Can we start at 9:30 instead?", "/messages/chat/#{@chat.id}", false, "messages", @chat.id ],
                   [ message.kind, message.title, message.body, message.address, message.alarm, message.channel, message.chat ]
      assert_equal t(NOW) + 24.hours, message.expires_at
    end
  end

  test "a message a day old by the time its push goes isn't sent, and the push log says so" do
    phone = give_phone(@daniel)
    with_push do |fake|
      say("student")
      travel_to(t(NOW) + 24.hours) { perform_enqueued_jobs(only: ChatPushJob) }

      assert_empty fake.sent
      assert_equal [ [ "chat_message", "expired", phone.id ] ], PushMessage.pluck(:kind, :outcome, :push_device_id)
    end
  end

  test "a coach's message goes to the person in the chat, opening the chat on the student side" do
    give_phone(@daniel)
    lisa = give_phone(@lisa)

    with_push do |fake|
      perform_enqueued_jobs { say("coach", "Yes, 9:30 works.") }

      assert_equal [ lisa.id ], fake.sent.map { _1.first.id }
      message = fake.sent.sole.last
      assert_equal [ "Daniel Reyes", "Yes, 9:30 works.", "/my/chat/daniel-reyes" ], [ message.title, message.body, message.address ]
    end
  end

  test "a staff message goes to both sides from HiCoach, never to the staff member who wrote it" do
    give_phone(@daniel)
    give_phone(@lisa)
    give_phone(@staff)

    with_push do |fake|
      perform_enqueued_jobs { say("staff", "We've moved this lesson to court 3.") }

      assert_equal [ [ @daniel.id, "HiCoach", "/messages/chat/#{@chat.id}" ], [ @lisa.id, "HiCoach", "/my/chat/daniel-reyes" ] ].sort,
                   sent(fake).map { |user_id, message| [ user_id, message.title, message.address ] }.sort
    end
  end

  test "the push waits a few seconds, and none goes to someone who had the chat open on screen meanwhile" do
    give_phone(@lisa)

    with_push do |fake|
      say("coach", "Running 5 minutes late.")
      assert_enqueued_with(job: ChatPushJob, at: t(NOW) + Push::CHAT_WAIT)
      # Lisa's open chat hears of the message and reads it.
      Chat::Unread.read_by_person(@chat.reload, now: t(NOW) + 2.seconds)
      travel_to(t(NOW) + Push::CHAT_WAIT) { perform_enqueued_jobs }

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
    end
  end

  test "a chat read before the message came still gets the push, and so does the other side of a staff message" do
    give_phone(@daniel)
    give_phone(@lisa)

    with_push do |fake|
      Chat::Unread.read_by_person(@chat, now: t(NOW) - 1.minute)
      say("staff", "Court 3 today, please.")
      # The coach has the chat open; Lisa read it a minute before.
      @chat.reload.update!(coach_read_at: t(NOW) + 1.second)
      travel_to(t(NOW) + Push::CHAT_WAIT) { perform_enqueued_jobs }

      assert_equal [ @lisa.id ], sent(fake).map(&:first)
    end
  end

  test "the coach's own read mark stops the push to the coach" do
    give_phone(@daniel)

    with_push do |fake|
      say("student")
      # Daniel's open chat reads it (POST /api/v1/coach/conversations/:id/read).
      @chat.reload.update!(coach_read_at: t(NOW) + 2.seconds)
      travel_to(t(NOW) + Push::CHAT_WAIT) { perform_enqueued_jobs }

      assert_empty fake.sent
    end
  end

  test "nothing goes to the person while the coach's account is switched off, even when it happens during the wait" do
    give_phone(@lisa)

    with_push do |fake|
      say("staff", "Daniel's lessons are on hold for now.")
      @daniel.update_columns(switched_off_at: t(NOW) + 1.second)
      travel_to(t(NOW) + Push::CHAT_WAIT) { perform_enqueued_jobs }

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
    end
  end

  # A coach who closed their own account leaves the chat for the student to read (Joshua, 21 Dec 2026).
  test "a staff message in the chat of a coach who closed their account reaches the person's phone" do
    give_phone(@lisa)

    with_push do |fake|
      @daniel.update_columns(closed_at: t(NOW) - 1.day)
      say("staff", "Daniel has left HiCoach. Write to us about your lessons.")
      travel_to(t(NOW) + Push::CHAT_WAIT) { perform_enqueued_jobs }

      assert_equal 1, fake.sent.size
      assert_equal 1, PushMessage.where(user_id: @lisa.id).count
    end
  end

  test "a reader whose sign-in ends before the push goes gets nothing" do
    give_phone(@daniel, exp: t(NOW) + 3.seconds)

    with_push do |fake|
      say("student")
      travel_to(t(NOW) + Push::CHAT_WAIT) { perform_enqueued_jobs }

      assert_empty fake.sent
    end
  end

  test "a staff message in a blocked chat still goes to both sides" do
    give_phone(@daniel)
    give_phone(@lisa)
    @chat.update!(blocked_by_person_at: t(NOW) - 1.day)

    with_push do |fake|
      perform_enqueued_jobs { say("staff", "We've seen your report and are looking into it.") }

      assert_equal [ @daniel.id, @lisa.id ].sort, sent(fake).map(&:first).sort
    end
  end

  test "a push log row is a notice's or a chat message's" do
    row = PushMessage.new(user: @daniel, kind: "chat_message", title: "Lisa Moh", body: "", address: "/messages", alarm: false, outcome: "sent")
    assert_not row.valid?
    row.message = say("student")
    assert row.valid?
  end

  test "the body is the start of the message, cut at a word" do
    give_phone(@daniel)
    long = "Hi Daniel, Chloe has a school trip on Saturday so she can't make the morning lesson. " \
           "Could we move it to Sunday afternoon, or skip this week and add a lesson next month?"

    with_push do |fake|
      perform_enqueued_jobs { say("student", "  #{long.gsub(' ', "  \n")}  ") }

      body = fake.sent.sole.last.body
      assert_equal "Hi Daniel, Chloe has a school trip on Saturday so she can't make the morning lesson. Could we move…", body
      assert_operator body.length, :<=, Push::ChatWords::BODY_LENGTH
    end
  end

  test "a card says the line the chat list shows for it" do
    give_phone(@lisa)

    with_push do |fake|
      perform_enqueued_jobs { say("coach", Chat::Cards.preview("booking_page"), card: "booking_page") }

      assert_equal [ "Daniel Reyes", "Booking page" ], [ fake.sent.sole.last.title, fake.sent.sole.last.body ]
    end
  end

  test "each try is in the push log under its message, without the message's words" do
    phone = give_phone(@daniel)

    notices = Notification.count
    with_push do |fake|
      fake.answer(Push::Result.failed("503 UNAVAILABLE", again: true))
      message = perform_enqueued_jobs { say("student") }

      rows = PushMessage.where(message: message).order(:created_at, :outcome).to_a
      assert_equal [ %w[failed sent], [ phone.id ] * 2, [ @daniel.id ] * 2 ], [ rows.map(&:outcome), rows.map(&:push_device_id), rows.map(&:user_id) ]
      assert rows.all? { _1.notification_id.nil? && _1.kind == "chat_message" && _1.title == "Lisa Moh" && _1.body == "" && !_1.alarm }
      assert_equal "/messages/chat/#{@chat.id}", rows.first.address
      assert_equal notices, Notification.count, "a chat message is no notice"
    end
  end

  test "nothing is queued for a message whose transaction rolls back" do
    give_phone(@daniel)

    ApplicationRecord.transaction(requires_new: true) do
      say("student")
      raise ActiveRecord::Rollback
    end

    assert_no_enqueued_jobs(only: ChatPushJob)
  end

  test "the v1 import can't push a chat message" do
    give_phone(@daniel)
    message = say("student")
    clear_enqueued_jobs

    assert_raises(Import::V1::Quiet::Reached) { Import::V1::Quiet.during { Push.send_for_chat(message) } }
    assert_no_enqueued_jobs
  end
end
