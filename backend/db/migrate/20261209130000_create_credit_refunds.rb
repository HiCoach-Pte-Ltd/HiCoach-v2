# The credit a coach gives back for a lesson they taught (spec, "Coach-issued credit refunds"): one
# row a lesson, holding the latest amount, when and by whom. A cancelled lesson's and a weather
# report's are on those records (waived_minutes).
class CreateCreditRefunds < ActiveRecord::Migration[8.1]
  def change
    create_table :credit_refunds, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.integer :waived_minutes
      t.datetime :waived_at
      t.references :waived_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
  end
end
