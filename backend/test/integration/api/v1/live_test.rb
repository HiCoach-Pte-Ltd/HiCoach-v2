require "test_helper"

# The live connection's ticket, and the signals an open chat screen gets (spec, "Chat, 8 Dec 2026").
class LiveApiTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  def chat = @chat ||= Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))

  def stream = ChatChannel.broadcasting_for(chat)

  test "POST /api/v1/live_ticket gives a ticket for this login that lasts a minute" do
    post "/api/v1/live_ticket", headers: auth(:lisa)
    assert_response :ok
    body = response.parsed_body
    assert_equal %w[expires_in ticket], body.keys.sort
    assert_equal 60, body["expires_in"]
    assert_equal users(:lisa), Chat::Live.user_for(body["ticket"])
    travel(61.seconds) { assert_nil Chat::Live.user_for(body["ticket"]) }
  end

  test "signed out, there is no ticket" do
    post "/api/v1/live_ticket"
    assert_response :unauthorized
  end

  # The login's other sign-ins connect again by themselves, with a new ticket; the one that ended gets none.
  %i[daniel lisa].each do |name|
    test "#{name} signing out closes the live connections at once, and the ended sign-in gets no new ticket" do
      headers, other = auth(name), auth(name)
      post "/api/v1/live_ticket", headers: headers
      ticket = response.parsed_body["ticket"]
      assert_broadcast_on("action_cable/#{users(name).to_gid_param}", type: "disconnect", reconnect: true) do
        delete "/api/v1/session", headers: headers
      end
      assert_response :no_content
      assert_nil Chat::Live.user_for(ticket)
      post "/api/v1/live_ticket", headers: headers
      assert_response :unauthorized
      post "/api/v1/live_ticket", headers: other
      assert_equal users(name), Chat::Live.user_for(response.parsed_body["ticket"])
    end
  end

  test "signing out works when the live connections can't be closed" do
    headers = auth(:daniel)
    ActionCable.server.stub(:remote_connections, -> { raise "no cable" }) { delete "/api/v1/session", headers: headers }
    assert_response :no_content
    get "/api/v1/me", headers: headers
    assert_response :unauthorized
  end

  test "a message is announced to the open chat, without its text" do
    headers = auth(:daniel)
    assert_broadcast_on(stream, { event: "message", by: "coach" }) do
      post "/api/v1/coach/conversations/#{chat.id}/messages", params: { text: "On my way." }, headers: headers, as: :json
    end
    assert_response :created
  end

  test "a student's and a staff message are announced as theirs" do
    assert_broadcast_on(stream, { event: "message", by: "student" }) do
      Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "Court 3?").call
    end
    assert_broadcast_on(stream, { event: "message", by: "staff" }) do
      Chat::Post.new(chat, sender: users(:priya), as: "staff", text: "HiCoach here.").call
    end
  end

  test "a message that is refused announces nothing" do
    assert_no_broadcasts(stream) do
      assert_raises(Requests::Refused) { Chat::Post.new(chat, sender: users(:lisa), as: "student", text: " ").call }
    end
  end

  test "the coach reading the chat is announced, so Seen can show on the other side" do
    headers = auth(:daniel)
    assert_broadcast_on(stream, { event: "read", by: "coach" }) do
      post "/api/v1/coach/conversations/#{chat.id}/read", headers: headers
    end
    assert_response :ok
  end

  test "a signal that can't be sent doesn't lose the message" do
    broken = Object.new
    def broken.broadcast(*) = raise(IOError, "the live server is away")
    # Made before the live server is swapped out: the first fixture read needs the real one.
    chat
    ActionCable.stub(:server, broken) do
      message = Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "Court 3?").call
      assert message.persisted?
    end
  end
end
