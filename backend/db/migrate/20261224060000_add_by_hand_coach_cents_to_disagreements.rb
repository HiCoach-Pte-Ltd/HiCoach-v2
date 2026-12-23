# How much of what somebody gave back in Airwallex's web app before the decision came off the coach's wallet: 0 when HiCoach
# pays it. Nil when nothing went back there, and for decisions from before staff were asked: nothing came off for those.
class AddByHandCoachCentsToDisagreements < ActiveRecord::Migration[8.1]
  def change
    add_column :disagreements, :by_hand_coach_cents, :integer
  end
end
