# A coach's old booking page addresses keep forwarding to the new one and are never given to another
# coach (spec, "Lesson links and Invite: answers of 7 Dec 2026").
class CreateCoachProfileOldSlugs < ActiveRecord::Migration[8.1]
  def change
    create_table :coach_profile_old_slugs, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.string :slug, null: false
      t.timestamps
    end
    add_index :coach_profile_old_slugs, :slug, unique: true
  end
end
