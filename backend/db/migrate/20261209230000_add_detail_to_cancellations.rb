# Why a coach's cancellation happened, beyond its reason (Joshua, 9 Dec 2026): an optional detail the
# coach picks, kept for HiCoach's figures and shown to the student.
class AddDetailToCancellations < ActiveRecord::Migration[8.1]
  def change
    add_column :cancellations, :detail, :string
  end
end
