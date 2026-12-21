require "test_helper"
require "support/v1_database"

# Given the made-up v1 chats (test/support/v1/chats.rb), what v2 holds after the import.
class Import::V1::ChatsTest < ActiveSupport::TestCase
  include V1Database::Connected

  # Monday 1 Mar 2027, noon in Singapore.
  NOW = Time.utc(2027, 3, 1, 4)

  def import(**options) = travel_to(NOW) { Import::V1::Run.call(write: true, **options) }

  def record(v1_table, name) = V1Import.find_by!(v1_table: v1_table, v1_id: V1Database.id(name))

  def chat(name) = Conversation.find(record("conversations", "chat-#{name}").v2_id)

  def why(v1_table, name) = record(v1_table, name).skip_reason

  def thread(chat) = chat.messages.order(:created_at, :id).map { [ _1.sent_by, _1.sender, _1.body ] }

  test "a coach and a student read the same thread, each message from the one who wrote it" do
    import

    chat = chat(:daniel_lisa)
    assert_equal [ moved(:daniel).coach_profile, moved(:lisa) ], [ chat.coach_profile, chat.person ]
    assert_equal [ [ "student", moved(:lisa), "Hi coach, can we move to 5pm?" ], [ "coach", moved(:daniel), "Sure, 5pm works." ] ], thread(chat).first(2)
    assert_equal Time.utc(2026, 11, 1, 2), chat.messages.order(:created_at).first.created_at

    travel_to(NOW) do
      student_side = Chat::StudentView.new(chat.coach_profile, chat.person).messages.map(&:text)
      assert_equal thread(chat).map(&:last), student_side
    end
  end

  test "two chats of the same two people become one, in time order" do
    report = import

    assert_equal chat(:daniel_lisa), chat(:daniel_lisa_second)
    assert_equal "Is Saturday still on?", thread(chat(:daniel_lisa)).last.last
    assert_equal Time.utc(2026, 12, 1, 5), chat(:daniel_lisa).last_message_at
    assert_equal Time.utc(2024, 12, 1), chat(:daniel_lisa).created_at
    assert_equal({ "same_two_people_as_another_chat" => 1 }, report.tables["chats"].joined)
    assert_equal 1, report.tables["chats"].notes["hidden_for_one_person"]
  end

  test "each side has read up to the last message v1 says they saw" do
    import

    chat = chat(:daniel_lisa)
    assert_equal [ Time.utc(2026, 11, 4), Time.utc(2026, 12, 1, 5) ], [ chat.coach_read_at, chat.person_read_at ]
    assert_equal 1, Chat::Unread.for_coach(chat.coach_profile)[chat.id]
    assert_nil chat(:maya_tom).person_read_at
  end

  test "a message with no words, one older than 2 years and one from a stranger are left out" do
    import

    assert_equal %w[no_text no_text older_than_two_years sender_not_in_chat],
                 [ why("messages", "message-photo"), why("messages", "message-blank"), why("messages", "message-too_old"), why("messages", "message-stranger") ]
    assert_not Message.exists?(body: [ "See you at Bishan.", "Wrong chat." ])
  end

  test "a message over 2,000 characters is written as several, cut at a space, in order" do
    report = import

    parts = chat(:daniel_lisa).messages.where("body LIKE 'drill%'").order(:created_at).pluck(:body)
    assert_equal 3, parts.size
    assert parts.all? { _1.length <= Message::MAX_LENGTH }
    assert_equal ([ "drill" ] * 750).join(" "), parts.join(" ")
    assert_equal 1, report.tables["messages"].notes["long_message_split"]
    assert_equal parts.first, Message.find(record("messages", "message-long").v2_id).body
  end

  test "a person listed twice in a chat counts once, and an admin who coaches is the coach" do
    import

    assert_equal [ [ "coach", moved(:maya), "Welcome, Tom." ] ], thread(chat(:maya_tom))
    assert_equal moved(:tom), chat(:maya_tom).person
  end

  test "chats that are not between one coach and one student are left out, and their messages with them" do
    report = import

    reasons = %i[ops_lisa group alone daniel_closed daniel_maya ben_priya daniel_chloe].index_with { why("conversations", "chat-#{_1}") }
    assert_equal({ ops_lisa: "chat_with_staff", group: "not_two_people", alone: "not_two_people", daniel_closed: "person_not_moved",
                   daniel_maya: "not_a_coach_and_a_student", ben_priya: "coach_and_student_both_ways", daniel_chloe: "no_messages_to_move" }, reasons)
    assert_equal "chat_not_moved", why("messages", "message-ops")
    assert_equal "chat_not_moved", why("messages", "message-orphan")
    assert_equal 1, report.tables["messages"].notes["in_a_chat_v1_no_longer_has"]
    assert_equal 2, Conversation.where(id: V1Import.where(v1_table: "conversations").select(:v2_id)).count
  end

  test "no chat waits for its coach, no reply time is kept and nobody is told" do
    # Queueing a job or sending anything stops the run (Import::V1::Quiet), so a run that ends told nobody.
    assert_no_difference([ "PushMessage.count", "Notification.count" ]) { import }

    moved_chats = Conversation.where(id: V1Import.where(v1_table: "conversations").select(:v2_id))
    assert_not moved_chats.where.not(waiting_since: nil).exists?
    assert_not Message.where(conversation: moved_chats).where.not(reply_seconds: nil).exists?
  end

  test "the report adds up" do
    report = import

    chats, messages = report.tables.values_at("chats", "messages")
    assert_equal [ 10, 2 ], [ chats.in_v1, chats.written ]
    assert_equal [ 16, 5 ], [ messages.in_v1, messages.written ]
    assert_equal({ "chat_not_moved" => 6, "no_text" => 3, "older_than_two_years" => 1, "sender_not_in_chat" => 1 }, messages.skipped)
  end
end
