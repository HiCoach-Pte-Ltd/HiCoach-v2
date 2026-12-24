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

    # An open chat's connection, with what it was told when it was closed.
    def open_as(user, sign_in: nil)
      connect params: { ticket: Chat::Live.ticket_for(user, sign_in: sign_in) }
      connection.define_singleton_method(:close) { |**said| @closed = said }
      connection
    end

    def closed(connection) = connection.tap(&:close_if_signed_out).instance_variable_get(:@closed)

    def app_sign_in(user) = user.allowlisted_jwts.create!(jti: SecureRandom.uuid, exp: 30.days.from_now)

    # The coach's app, the student's app and the student on hicoach.app, whose sign-in has no row.
    { "the coach's app" => [ :daniel, true ], "the student's app" => [ :lisa, true ],
      "the student's page" => [ :lisa, false ] }.each do |where, (name, app)|
      test "#{where}: an open chat stays while its sign-in stands, and closes once the password changes or the account is off" do
        user = users(name)
        assert_nil closed(open_as(user, sign_in: (app_sign_in(user) if app)))

        changed = open_as(user, sign_in: (app_sign_in(user) if app))
        user.update!(password: "new-horse-battery")
        assert_equal({ reason: "unauthorized", reconnect: false }, closed(changed))

        off = open_as(user, sign_in: (app_sign_in(user) if app))
        Identity::Access.shut!(user, :switched_off_at, now: Time.current)
        assert_equal({ reason: "unauthorized", reconnect: false }, closed(off))
      end
    end

    %i[daniel lisa].each do |name|
      test "#{name}'s open chat closes once its own sign-in ended or ran out, not when another did" do
        user = users(name)
        mine, other = app_sign_in(user), app_sign_in(user)
        connection = open_as(user, sign_in: mine)
        other.destroy!
        assert_nil closed(connection)
        travel(30.days + 1.second) { assert_equal({ reason: "unauthorized", reconnect: false }, closed(connection)) }

        connection = open_as(user, sign_in: mine)
        mine.destroy!
        assert_equal({ reason: "unauthorized", reconnect: false }, closed(connection))
      end

      test "a ticket #{name} got just before signing out, or before the password changed, opens nothing" do
        user = users(name)
        sign_in = app_sign_in(user)
        ticket = Chat::Live.ticket_for(user, sign_in: sign_in)
        sign_in.destroy!
        assert_reject_connection { connect params: { ticket: ticket } }

        ticket = Chat::Live.ticket_for(user)
        user.update!(password: "new-horse-battery")
        assert_reject_connection { connect params: { ticket: ticket } }
      end
    end

    test "an open chat on hicoach.app closes once its own browser signed out, not when another did" do
      user = users(:lisa)
      mine, other = Array.new(2) { Struct.new(:id, :user_id).new(Rack::Session::SessionId.new(SecureRandom.hex), user.id) }
      connect params: { ticket: Chat::Live.ticket_for(user, browser: mine) }
      connection.define_singleton_method(:close) { |**said| @closed = said }
      EndedWebSignIn.add(other)
      assert_nil closed(connection)
      EndedWebSignIn.add(mine)
      assert_equal({ reason: "unauthorized", reconnect: false }, closed(connection))
    end

    test "a ticket made for something else is refused" do
      other = users(:daniel).signed_id(purpose: :something_else, expires_in: 1.minute)
      assert_reject_connection { connect params: { ticket: other } }
    end
  end
end
