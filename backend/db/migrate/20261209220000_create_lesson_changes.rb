# Each change HiCoach's staff made to an upcoming lesson (Admin::ChangeLesson): who, when, why, for
# this lesson or this and later ones, and the time, place and distance charge before and after.
class CreateLessonChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :lesson_changes, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true
      t.references :staff, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :scope, null: false
      t.text :reason, null: false
      t.jsonb :was, null: false, default: {}
      t.jsonb :became, null: false, default: {}
      t.timestamps
    end
  end
end
