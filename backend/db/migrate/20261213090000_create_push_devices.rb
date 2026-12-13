# The phone a sign-in uses, for push (slice 8, piece 1). A phone belongs to one sign-in: the row
# goes with its allowlisted_jwts row, by the database's cascade, so signing out, switching an account
# off and a password change (both `delete_all`) remove it too.
class CreatePushDevices < ActiveRecord::Migration[8.1]
  def change
    create_table :push_devices, id: :uuid do |t|
      t.string :token, null: false, index: { unique: true }
      t.string :platform, null: false
      t.references :allowlisted_jwt, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.boolean :allows_notifications, null: false
      t.boolean :allows_alarm, null: false
      t.string :app_version, null: false
      t.datetime :last_seen_at, null: false
      t.timestamps
      t.check_constraint "platform IN ('ios', 'android')", name: "push_devices_platform"
    end
  end
end
