require "test_helper"

class ChatChannelTest < ActionCable::Channel::TestCase
  setup { @chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa)) }

  test "the coach listens to their chat" do
    stub_connection current_user: users(:daniel)
    subscribe id: @chat.id
    assert subscription.confirmed?
    assert_has_stream_for @chat
  end

  test "the person the coach chats with listens too" do
    stub_connection current_user: users(:lisa)
    subscribe id: @chat.id
    assert subscription.confirmed?
    assert_has_stream_for @chat
  end

  test "anyone else is refused" do
    stub_connection current_user: users(:priya)
    subscribe id: @chat.id
    assert subscription.rejected?
  end

  test "another coach is refused" do
    stub_connection current_user: users(:other_coach)
    subscribe id: @chat.id
    assert subscription.rejected?
  end

  test "a chat that doesn't exist is refused" do
    stub_connection current_user: users(:daniel)
    subscribe id: "not-a-chat"
    assert subscription.rejected?
  end

  test "an open chat asks once a minute whether its sign-in still stands" do
    asked = 0
    stub_connection current_user: users(:daniel)
    connection.define_singleton_method(:close_if_signed_out) { asked += 1 }
    subscribe id: @chat.id
    (check, options), * = ChatChannel.periodic_timers
    assert_equal({ every: 1.minute }, options)
    subscription.instance_exec(&check)
    assert_equal 1, asked
  end
end
