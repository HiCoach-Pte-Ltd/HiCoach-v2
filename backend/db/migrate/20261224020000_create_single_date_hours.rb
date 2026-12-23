# A coach's hours on one date, in place of their usual weekly hours that day, as the old app had them (SingleDateHours).
class CreateSingleDateHours < ActiveRecord::Migration[8.1]
  def change
    create_table :single_date_hours, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :on, null: false
      t.integer :start_minute, null: false
      t.integer :end_minute, null: false
      t.timestamps
    end
    add_index :single_date_hours, %i[coach_profile_id on start_minute], unique: true
  end
end
