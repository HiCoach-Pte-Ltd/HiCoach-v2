# The photos and PDFs each side adds to a disagreement about a lesson (spec, "Weather reports, coach
# no-show and contests", Joshua, 11 Dec 2026). disagreement_id and attached_at stay empty from the
# upload link being given until the file is sent with the words, or added to them.
class CreateDisagreementFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :disagreement_files, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true
      t.references :disagreement, type: :uuid, foreign_key: true
      t.references :uploaded_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :side, null: false
      t.string :key, null: false, index: { unique: true }
      t.string :name, null: false
      t.string :content_type, null: false
      t.datetime :attached_at
      t.timestamps
    end
    add_index :disagreement_files, :attached_at
  end
end
