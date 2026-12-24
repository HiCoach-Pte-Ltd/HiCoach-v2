# A line HiCoach shows on top of every screen of the phone apps (AppNotice): one per kind of phone.
class CreateAppNotices < ActiveRecord::Migration[8.1]
  def change
    create_table :app_notices, id: :uuid do |t|
      t.string :platform, null: false, index: { unique: true }
      t.string :words, null: false
      t.string :to_version
      t.references :written_by, null: false, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
      t.check_constraint "platform IN ('ios', 'android')", name: "app_notices_platform"
    end
  end
end
