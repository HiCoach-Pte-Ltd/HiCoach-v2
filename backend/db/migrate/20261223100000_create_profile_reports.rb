# A student or parent asks HiCoach to look at a coach's profile (ProfileReport), and any one person may have a
# report open on a review, where only one could be open for each review before.
class CreateProfileReports < ActiveRecord::Migration[8.1]
  def change
    create_table :profile_reports, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :reporter, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.text :reason, null: false
      t.datetime :dealt_with_at
      t.references :dealt_with_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :profile_reports, %i[coach_profile_id reporter_id], unique: true, where: "dealt_with_at IS NULL", name: "index_profile_reports_open"
    add_check_constraint :profile_reports, "char_length(reason) <= 500", name: "profile_reports_reason"

    remove_index :review_reports, column: :review_id, unique: true, where: "handled_at IS NULL", name: "index_review_reports_open"
    add_index :review_reports, %i[review_id reporter_id], unique: true, where: "handled_at IS NULL", name: "index_review_reports_open"
  end
end
