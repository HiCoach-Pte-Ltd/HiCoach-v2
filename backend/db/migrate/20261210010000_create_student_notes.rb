# The coach's one private note about a student, kept per child (spec: docs/superpowers/specs/
# 2026-12-10-student-page-design.md, decided by Joshua on 10 Dec 2026). Only that coach sees it.
class CreateStudentNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :student_notes, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true, index: false
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.text :body, null: false
      t.timestamps
    end
    add_index :student_notes, %i[coach_profile_id learner_id], unique: true
  end
end
