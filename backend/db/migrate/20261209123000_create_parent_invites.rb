# "Add another parent" (spec, "Parents and children", 9 Dec 2026): a parent makes a link that works
# once and for 7 days; the person who opens it signs in and becomes a parent of the child too. A
# guardian link remembers who sent the link it came from, because that parent can remove it again.
class CreateParentInvites < ActiveRecord::Migration[8.1]
  def change
    create_table :parent_invites, id: :uuid do |t|
      t.string :code, null: false
      t.references :learner, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :invited_by, type: :uuid, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.references :used_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.timestamps
    end
    add_index :parent_invites, :code, unique: true

    add_reference :guardian_links, :invited_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
  end
end
