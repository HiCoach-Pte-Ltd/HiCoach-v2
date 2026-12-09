# Each step of a lesson's or group class's life, with its time (Joshua, 9 Dec 2026): made, accepted,
# declined, moved, cancelled, and when the other side first saw a cancellation. The admin panel
# shows a lesson's steps and how long people take to answer (Admin::ResponseTimes).
class CreateLessonEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :lesson_events, id: :uuid do |t|
      t.references :lesson, type: :uuid, foreign_key: true
      t.references :group_class, type: :uuid, foreign_key: true
      t.references :user, type: :uuid, foreign_key: true
      t.string :kind, null: false
      t.datetime :at, null: false
      t.jsonb :data, default: {}, null: false
      t.timestamps
    end
    add_index :lesson_events, %i[kind at]
  end
end
