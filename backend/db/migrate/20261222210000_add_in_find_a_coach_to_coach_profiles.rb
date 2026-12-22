# The coach's "Show me in Find a coach" switch, on to start with, and the end of the "Trial Class" tag (spec,
# "Decisions of 21 Dec 2026"). CoachProfile refuses a tag it doesn't know, so a coach who had it would not save.
class AddInFindACoachToCoachProfiles < ActiveRecord::Migration[8.1]
  def up
    add_column :coach_profiles, :in_find_a_coach, :boolean, null: false, default: true
    execute "UPDATE coach_profiles SET tags = array_remove(tags, 'trial_class') WHERE 'trial_class' = ANY(tags)"
  end

  def down
    remove_column :coach_profiles, :in_find_a_coach
  end
end
