# The side of the app a notice is for ("coach" or "student"), fixed when Notify records it (slice 8,
# piece 12). Push::Words worked it out from the lesson, series, class or holiday, which can be gone by
# the time the list of notices reads it. Rows from before this column have none (Push::Words#coach?).
class AddSideToNotifications < ActiveRecord::Migration[8.1]
  def change
    add_column :notifications, :side, :string
  end
end
