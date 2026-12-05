# What the coach's Requests screen shows besides the time: the student's note on each kind of
# request, where a series wants to meet and when it starts, and a learner's photo.
class AddRequestDetails < ActiveRecord::Migration[8.1]
  def change
    add_column :recurring_series, :starts_on, :date, null: false           # first lesson's date, Singapore
    add_column :recurring_series, :location_name, :string
    add_column :recurring_series, :student_note_for_coach, :text
    add_column :reschedule_requests, :student_note_for_coach, :text
    add_column :learners, :photo_url, :string
  end
end
