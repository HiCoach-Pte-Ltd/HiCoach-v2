# Apple Calendar through the iPhone (slice 9, piece 1). A calendar connection is now Google's or an
# iPhone's. An iPhone's carries the phone's own id (made by the app) and the sign-in it was turned on
# in: the row goes with its allowlisted_jwts row, by the database's cascade, as push_devices does, so
# signing out, switching the account off, a password change and the 30 days running out end it.
#
# Busy times now belong to the connection they came from, and go with it, so reading Google replaces
# only Google's. The ones already held are Google's: each goes to its person's latest connection, and
# one whose person has none (it blocked nothing: every reader asks for a connection first) is dropped.
# A connection's events go with it too, so a sign-in ending (signing out, switching off, the nightly
# sweep of a whole batch) is never refused by an event row of its iPhone.
class AddIphoneToCalendarConnections < ActiveRecord::Migration[8.1]
  def up
    add_column :calendar_connections, :provider, :string, null: false, default: "google"
    change_column_null :calendar_connections, :google_account, true
    add_column :calendar_connections, :phone_id, :string
    add_reference :calendar_connections, :allowlisted_jwt, type: :uuid, foreign_key: { on_delete: :cascade }, index: { unique: true }
    add_check_constraint :calendar_connections, "provider IN ('google', 'iphone')", name: "calendar_connections_provider"
    add_check_constraint :calendar_connections, "provider <> 'google' OR google_account IS NOT NULL", name: "calendar_connections_google"
    add_check_constraint :calendar_connections, "provider <> 'iphone' OR (phone_id IS NOT NULL AND allowlisted_jwt_id IS NOT NULL)",
                         name: "calendar_connections_iphone"
    # One iPhone per person: the same phone sent twice at once can't make two.
    add_index :calendar_connections, :user_id, unique: true, where: "provider = 'iphone'", name: "index_calendar_connections_one_iphone"

    add_reference :calendar_busy_blocks, :calendar_connection, type: :uuid, foreign_key: { on_delete: :cascade }
    execute <<~SQL
      UPDATE calendar_busy_blocks SET calendar_connection_id = (
        SELECT id FROM calendar_connections WHERE calendar_connections.user_id = calendar_busy_blocks.user_id
        ORDER BY created_at DESC LIMIT 1)
    SQL
    execute "DELETE FROM calendar_busy_blocks WHERE calendar_connection_id IS NULL"
    change_column_null :calendar_busy_blocks, :calendar_connection_id, false

    remove_foreign_key :calendar_events, :calendar_connections
    add_foreign_key :calendar_events, :calendar_connections, on_delete: :cascade
  end

  def down
    remove_foreign_key :calendar_events, :calendar_connections
    add_foreign_key :calendar_events, :calendar_connections
    # Without their connection, an iPhone's busy times would block as if they were Google's.
    execute <<~SQL
      DELETE FROM calendar_busy_blocks WHERE calendar_connection_id IN (SELECT id FROM calendar_connections WHERE provider <> 'google')
    SQL
    remove_reference :calendar_busy_blocks, :calendar_connection, foreign_key: true
    execute "DELETE FROM calendar_connections WHERE provider <> 'google'"
    remove_index :calendar_connections, name: "index_calendar_connections_one_iphone"
    remove_check_constraint :calendar_connections, name: "calendar_connections_iphone"
    remove_check_constraint :calendar_connections, name: "calendar_connections_google"
    remove_check_constraint :calendar_connections, name: "calendar_connections_provider"
    remove_reference :calendar_connections, :allowlisted_jwt, foreign_key: true
    remove_column :calendar_connections, :phone_id
    change_column_null :calendar_connections, :google_account, false
    remove_column :calendar_connections, :provider
  end
end
