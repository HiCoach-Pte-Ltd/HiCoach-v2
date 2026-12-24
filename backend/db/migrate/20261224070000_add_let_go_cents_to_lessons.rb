# What HiCoach let go of the money still owed for a lesson, while the rest stays owed (Disagreements::GiveBack, M232).
class AddLetGoCentsToLessons < ActiveRecord::Migration[8.1]
  def change
    add_column :lessons, :let_go_cents, :integer, default: 0, null: false
  end
end
