# A disagreement, and the photos and PDFs sent with it, can be about a student's place in a group class (Disagreement).
# charge_cents: what ChargeAfterAll charges for a place a paid month covered, when its money had gone back already.
class AddGroupClassPlaceToDisagreements < ActiveRecord::Migration[8.1]
  def change
    change_column_null :disagreements, :lesson_id, true
    add_reference :disagreements, :group_class_place, type: :uuid, foreign_key: true, index: { unique: true }
    add_check_constraint :disagreements, "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "disagreements_one_subject"
    add_column :disagreements, :charge_cents, :integer

    change_column_null :disagreement_files, :lesson_id, true
    add_reference :disagreement_files, :group_class_place, type: :uuid, foreign_key: true
    add_check_constraint :disagreement_files, "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "disagreement_files_one_subject"
  end
end
