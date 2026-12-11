# The one-time import from v1 (docs/superpowers/plans/2026-12-12-v1-import.md).
class CreateV1Imports < ActiveRecord::Migration[8.1]
  def change
    # What became of each v1 row the import looked at: the v2 row it was written as, or the reason it
    # was left out. Ids and reason codes only, never a person's details.
    create_table :v1_imports, id: :uuid do |t|
      t.string :v1_table, null: false
      t.uuid :v1_id, null: false
      t.string :v2_table
      t.uuid :v2_id
      t.string :skip_reason
      t.datetime :created_at, null: false

      # One v1 row gives at most one row in a v2 table, and is left out at most once. That a row isn't
      # both written and left out is checked at the end of a run (Import::V1::Run): an index can't say it.
      t.index %i[v1_table v1_id v2_table], unique: true
      t.index %i[v1_table v1_id], unique: true, where: "v2_table IS NULL"
      t.check_constraint "(v2_table IS NULL) = (v2_id IS NULL) AND (v2_id IS NULL) <> (skip_reason IS NULL)",
                         name: "v1_imports_written_or_skipped"
    end

    # The Google and Apple ids v1 held for a login, as v1 stored them. Sign-in doesn't read them: v2
    # trusts only an id it has checked itself (users.google_uid, users.apple_uid).
    change_table :users, bulk: true do |t|
      t.string :v1_google_uid
      t.string :v1_apple_uid
    end
  end
end
