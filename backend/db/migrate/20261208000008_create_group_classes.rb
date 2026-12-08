# Group classes (spec, "Group classes", answers of 8 Dec 2026): a class several students join through
# one link, and a place for each student who has joined. rates is the coach's hourly rate per
# student by class size, {"1" => 10000, "2" => 6000}.
class CreateGroupClasses < ActiveRecord::Migration[8.1]
  def change
    create_table :group_classes, id: :uuid do |t|
      t.string :code, null: false
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.string :location_name, null: false
      t.integer :capacity, null: false
      t.integer :min_students, null: false, default: 1
      t.jsonb :rates, null: false, default: {}
      t.string :title
      t.text :description
      t.string :prerequisite
      t.string :status, null: false, default: "open"
      t.timestamps
    end
    add_index :group_classes, :code, unique: true
    add_index :group_classes, %i[coach_profile_id starts_at]

    create_table :group_class_places, id: :uuid do |t|
      t.references :group_class, type: :uuid, null: false, foreign_key: true
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :status, null: false, default: "confirmed"
      t.timestamps
    end
    add_index :group_class_places, %i[group_class_id learner_id], unique: true
  end
end
