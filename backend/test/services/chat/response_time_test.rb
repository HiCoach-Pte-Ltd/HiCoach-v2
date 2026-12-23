require "test_helper"

class ChatResponseTimeTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)

  def chat_with(user) = Conversation.create!(coach_profile: daniel, person: users(user))

  def say(conversation, as, at, text: "Hello", sender: nil)
    sender ||= as == "coach" ? users(:daniel) : conversation.person
    Chat::Post.new(conversation, sender: sender, as: as, text: text, now: t(at)).call
  end

  # A student's message at noon on `day`, answered `minutes` later.
  def answered_in(conversation, day, minutes)
    say(conversation, "student", "#{day} 12:00")
    say(conversation, "coach", (t("#{day} 12:00") + minutes.minutes).strftime("%Y-%m-%d %H:%M"))
  end

  def line(now = "2026-12-12 08:45") = Chat::ResponseTime.new(daniel, now: t(now)).line

  test "the clock runs from the student's first unanswered message to the coach's next message" do
    chat = chat_with(:lisa)
    say(chat, "student", "2026-12-11 14:00")
    say(chat, "student", "2026-12-11 14:10")
    assert_equal t("2026-12-11 14:00"), chat.reload.waiting_since
    reply = say(chat, "coach", "2026-12-11 14:30")
    assert_equal 30 * 60, reply.reply_seconds
    assert_nil chat.reload.waiting_since
    # A second message from the coach answers nothing.
    assert_nil say(chat, "coach", "2026-12-11 14:31").reply_seconds
  end

  test "a coach who writes first has no reply time" do
    chat = chat_with(:lisa)
    assert_nil say(chat, "coach", "2026-12-11 14:00").reply_seconds
    assert_nil chat.reload.waiting_since
  end

  test "the night isn't counted" do
    chat = chat_with(:lisa)
    say(chat, "student", "2026-12-11 23:00")
    assert_equal 30 * 60, say(chat, "coach", "2026-12-12 10:30").reply_seconds
  end

  test "a HiCoach message is not the coach's reply: the clock keeps running" do
    chat = chat_with(:lisa)
    say(chat, "student", "2026-12-11 14:00")
    staff = say(chat, "staff", "2026-12-11 15:00", sender: users(:other_coach))
    assert_nil staff.reply_seconds
    assert_equal t("2026-12-11 14:00"), chat.reload.waiting_since
    assert_equal 2 * 3600, say(chat, "coach", "2026-12-11 16:00").reply_seconds
  end

  test "it shows only from 5 replies, as the middle one" do
    chat = chat_with(:lisa)
    [ 5, 10, 50, 200 ].each_with_index { |minutes, i| answered_in(chat, "2026-12-0#{i + 1}", minutes) }
    assert_nil line
    answered_in(chat, "2026-12-05", 400)
    # 5, 10, 50, 200 and 400 minutes: the middle one is 50 minutes, whatever the slow ones were.
    assert_equal 50 * 60, Chat::ResponseTime.new(daniel, now: t("2026-12-12 08:45")).seconds
    assert_equal "Usually replies within 1 hour", line
  end

  test "an even number of replies takes the middle two's average" do
    chat = chat_with(:lisa)
    [ 5, 10, 20, 40, 50, 60 ].each_with_index { |minutes, i| answered_in(chat, "2026-12-0#{i + 1}", minutes) }
    assert_equal 30 * 60, Chat::ResponseTime.new(daniel, now: t("2026-12-12 08:45")).seconds
    assert_equal "Usually replies within 30 minutes", line
  end

  test "replies in every one of the coach's chats count, another coach's don't" do
    [ :lisa, :priya, :alex ].each_with_index do |user, i|
      chat = chat_with(user)
      answered_in(chat, "2026-12-0#{i + 1}", 10)
      answered_in(chat, "2026-12-0#{i + 4}", 10)
    end
    assert_equal "Usually replies within 15 minutes", line
    assert_nil Chat::ResponseTime.new(coach_profiles(:mei)).line
  end

  test "replies older than 30 days don't count" do
    chat = chat_with(:lisa)
    (1..5).each { |day| answered_in(chat, "2026-11-0#{day}", 10) }
    assert_equal "Usually replies within 15 minutes", line("2026-11-20 09:00")
    # The reply of 1 Nov, 12:10 pm, is 30 days old on 1 Dec at 12:10 pm; the other four are too few.
    assert_equal "Usually replies within 15 minutes", line("2026-12-01 12:09")
    assert_nil line("2026-12-01 12:11")
    assert_nil line("2026-12-12 08:45")
  end

  test "a coach who closed their account has no reply time" do
    chat = chat_with(:lisa)
    (1..5).each { |day| answered_in(chat, "2026-12-0#{day}", 10) }
    assert_equal "Usually replies within 15 minutes", line
    users(:daniel).update_columns(closed_at: t("2026-12-12 08:00"))
    daniel.reload
    assert_nil line
  end

  test "the steps, up to a day and beyond" do
    chat = chat_with(:lisa)
    wording = lambda do |minutes|
      Message.delete_all
      chat.update!(waiting_since: nil)
      (1..5).each do |day|
        say(chat, "student", "2026-12-0#{day} 12:00")
        # Set straight on the reply, so a time longer than a day's counted hours can be tried.
        say(chat, "coach", "2026-12-0#{day} 12:01").update!(reply_seconds: minutes * 60)
      end
      line
    end
    assert_equal "Usually replies within 15 minutes", wording.call(15)
    assert_equal "Usually replies within 30 minutes", wording.call(16)
    assert_equal "Usually replies within 1 hour", wording.call(60)
    assert_equal "Usually replies within 2 hours", wording.call(61)
    assert_equal "Usually replies within 4 hours", wording.call(240)
    assert_equal "Usually replies within 8 hours", wording.call(241)
    assert_equal "Usually replies within 1 day", wording.call(12 * 60)
    assert_equal "Usually replies in more than a day", wording.call(12 * 60 + 1)
  end

  test "a chat is on the not-answering list once the student has waited 24 hours" do
    chat = chat_with(:lisa)
    say(chat, "student", "2026-12-11 08:00")
    assert_empty Conversation.not_answered(t("2026-12-12 07:59"))
    assert_equal [ chat ], Conversation.not_answered(t("2026-12-12 08:00")).to_a
    # A HiCoach message doesn't take it off the list; the coach's reply does.
    say(chat, "staff", "2026-12-12 09:00", sender: users(:other_coach))
    assert_equal [ chat ], Conversation.not_answered(t("2026-12-12 10:00")).to_a
    say(chat, "coach", "2026-12-12 10:30")
    assert_empty Conversation.not_answered(t("2026-12-12 11:00"))
  end

  test "an empty message and one over 2,000 characters are refused" do
    chat = chat_with(:lisa)
    empty = assert_raises(Requests::Refused) { say(chat, "student", "2026-12-11 08:00", text: "  \n ") }
    assert_equal [ "invalid_message", "Type a message.", 422 ], [ empty.code, empty.message, empty.http_status ]
    long = assert_raises(Requests::Refused) { say(chat, "student", "2026-12-11 08:00", text: "a" * 2001) }
    assert_equal "Keep a message to 2,000 characters.", long.message
    assert_equal 2000, say(chat, "student", "2026-12-11 08:00", text: "  #{'a' * 2000}\n").body.length
    assert_equal 1, chat.messages.count
  end

  test "when a message was sent, as the list and the chat say it" do
    now = t("2026-12-12 08:45")
    assert_equal [ "8:30 am", "Yesterday", "Sun", "5 Dec", "25 Dec 2025" ],
                 [ "2026-12-12 08:30", "2026-12-11 23:59", "2026-12-06 09:00", "2026-12-05 09:00", "2025-12-25 09:00" ]
                   .map { Chat::Labels.short(t(_1), now) }
    assert_equal [ "Today", "Yesterday", "Thu 10 Dec", "Thu 25 Dec 2025" ],
                 [ "2026-12-12 00:00", "2026-12-11 09:00", "2026-12-10 09:00", "2025-12-25 09:00" ].map { Chat::Labels.day(t(_1), now) }
  end
end
