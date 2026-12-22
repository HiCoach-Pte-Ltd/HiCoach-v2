# The security log (SecurityEvent; small choice 6 of 21 Dec 2026).
class CreateSecurityEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :security_events, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true, index: false
      t.string :kind, null: false
      t.string :way, null: false
      t.string :place, null: false
      t.datetime :created_at, null: false, index: true
      t.index %i[user_id created_at]
    end
  end
end
