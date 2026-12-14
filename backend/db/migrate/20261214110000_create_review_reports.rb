# A coach's report of a review about them, and what staff did about reviews (slice 11, piece 5; spec, "Find
# a coach, 14 Dec 2026").
#
# review_reports: the coach (reporter) asks HiCoach to look at a review, with a reason if they want, up to
# 300 characters. One open report for each review (the partial unique index), so a report sent twice, or
# again while staff haven't looked, stays one row. Staff close it (handled_at, handled_by) by hiding the
# review ("hidden") or leaving it ("left").
#
# review_moderations: every time staff hid a review or showed it again, who and when, and why for a hiding.
# The review itself keeps only the hiding in force (reviews.hidden_*), which showing again clears. A row is
# kept by author and coach as well as by review: a hiding outlives the review, so when the author deletes it
# the row stays (review_id set to null) and a review written again starts hidden (Reviews::Write). It goes
# only with the author's login or the coach's profile.
#
# A review's reports go with it when its author deletes it.
class CreateReviewReports < ActiveRecord::Migration[8.1]
  def change
    create_table :review_reports, id: :uuid do |t|
      t.references :review, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :reporter, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.text :reason
      t.datetime :handled_at
      t.references :handled_by, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.string :outcome
      t.timestamps
    end
    add_index :review_reports, :review_id, unique: true, where: "handled_at IS NULL", name: "index_review_reports_open"
    add_check_constraint :review_reports, "char_length(reason) <= 300", name: "review_reports_reason"
    add_check_constraint :review_reports, "outcome IN ('hidden', 'left')", name: "review_reports_outcome"
    add_check_constraint :review_reports, "(handled_at IS NULL) = (outcome IS NULL)", name: "review_reports_handled"

    create_table :review_moderations, id: :uuid do |t|
      t.references :review, type: :uuid, foreign_key: { on_delete: :nullify }
      t.references :author, type: :uuid, null: false, foreign_key: { to_table: :users, on_delete: :cascade }, index: false
      t.references :coach_profile, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :staff, type: :uuid, null: false, foreign_key: { to_table: :users }, index: false
      t.string :action, null: false
      t.text :reason
      t.datetime :created_at, null: false
    end
    add_index :review_moderations, %i[author_id coach_profile_id created_at], name: "index_review_moderations_on_author_and_coach"
    add_check_constraint :review_moderations, "action IN ('hidden', 'shown')", name: "review_moderations_action"
  end
end
