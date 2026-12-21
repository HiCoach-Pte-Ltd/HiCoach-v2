# The oldest version of the app HiCoach still supports, one row for iPhone and one for Android, set by staff
# in the admin panel (AppVersion; spec, "The app", "Update required"). No row means every version is allowed.
class CreateOldestAppVersions < ActiveRecord::Migration[8.1]
  def change
    create_table :oldest_app_versions, id: :uuid do |t|
      t.string :platform, null: false, index: { unique: true }
      t.string :version, null: false
      t.references :changed_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.timestamps
      t.check_constraint "platform IN ('ios', 'android')", name: "oldest_app_versions_platform"
    end
  end
end
