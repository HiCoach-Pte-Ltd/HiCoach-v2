# Weekly group classes (spec, "Group classes", "Weekly classes", 8 Dec 2026): a class that runs
# every week until the coach stops it or its end date. The series carries the one link and what
# every week's class is made from; each week is a group_classes row, made 4 weeks ahead. A member
# is a student who joined: they have a place in every week's class.
class CreateGroupClassSeries < ActiveRecord::Migration[8.1]
  def change
    create_table :group_class_series, id: :uuid do |t|
      t.string :code, null: false
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      t.integer :weekday, null: false
      t.integer :start_minute, null: false
      t.integer :duration_minutes, null: false
      t.date :starts_on, null: false
      t.date :ends_on
      t.string :location_name, null: false
      t.integer :capacity, null: false
      t.integer :min_students, null: false, default: 1
      t.jsonb :rates, null: false, default: {}
      t.string :title
      t.text :description
      t.string :prerequisite
      t.string :status, null: false, default: "active"
      t.date :weeks_created_until
      t.timestamps
    end
    add_index :group_class_series, :code, unique: true

    add_reference :group_classes, :group_class_series, type: :uuid, foreign_key: true

    create_table :group_class_members, id: :uuid do |t|
      t.references :group_class_series, type: :uuid, null: false, foreign_key: true
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :status, null: false, default: "confirmed"
      t.timestamps
    end
    add_index :group_class_members, %i[group_class_series_id learner_id], unique: true,
                                                                           name: "index_group_class_members_on_series_and_learner"
  end
end
