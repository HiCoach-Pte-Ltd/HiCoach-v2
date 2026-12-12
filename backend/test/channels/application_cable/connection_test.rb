require "test_helper"

module ApplicationCable
  class ConnectionTest < ActionCable::Connection::TestCase
    test "a ticket opens the connection as the login it was given to" do
      connect params: { ticket: Chat::Live.ticket_for(users(:daniel)) }
      assert_equal users(:daniel), connection.current_user
    end

    test "no ticket and a made-up one are refused" do
      assert_reject_connection { connect }
      assert_reject_connection { connect params: { ticket: "made-up" } }
    end

    test "a ticket is refused once its minute is over" do
      ticket = Chat::Live.ticket_for(users(:daniel))
      travel 2.minutes do
        assert_reject_connection { connect params: { ticket: ticket } }
      end
    end

    test "a ticket is refused once its account is switched off" do
      ticket = Chat::Live.ticket_for(users(:daniel))
      users(:daniel).update_columns(switched_off_at: Time.current)

      assert_reject_connection { connect params: { ticket: ticket } }
    end

    test "a ticket made for something else is refused" do
      other = users(:daniel).signed_id(purpose: :something_else, expires_in: 1.minute)
      assert_reject_connection { connect params: { ticket: other } }
    end
  end
end
