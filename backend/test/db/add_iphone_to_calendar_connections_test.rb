require "test_helper"
require Rails.root.join("db/migrate/20261213220000_add_iphone_to_calendar_connections")

# The migration that ties busy times to their connection (slice 9, piece 1), run down and up again
# inside the test's transaction (Postgres changes tables inside one): the busy times already held go to
# their person's latest connection, and one whose person has no connection is dropped.
class AddIphoneToCalendarConnectionsTest < ActiveSupport::TestCase
  def db = ActiveRecord::Base.connection

  teardown { [ CalendarBusyBlock, CalendarConnection ].each(&:reset_column_information) }

  test "busy times go to the person's latest connection, and one with no connection is dropped" do
    migration = AddIphoneToCalendarConnections.new
    migration.verbose = false
    migration.migrate(:down)

    daniel, mei = users(:daniel).id, users(:other_coach).id
    older = SecureRandom.uuid
    db.execute(<<~SQL)
      INSERT INTO calendar_connections (id, user_id, google_account, created_at, updated_at)
      VALUES ('#{older}', '#{daniel}', 'older@gmail.example', now() - interval '30 days', now() - interval '30 days');
      DELETE FROM calendar_connections WHERE user_id = '#{mei}';
    SQL
    migration.migrate(:up)

    rows = db.select_rows("SELECT b.user_id, b.calendar_connection_id FROM calendar_busy_blocks b ORDER BY b.user_id")
    assert_equal [ [ daniel, calendar_connections(:daniel).id ] ], rows, "Daniel's goes to his latest connection; Mei's, with none, is gone"
  end
end
