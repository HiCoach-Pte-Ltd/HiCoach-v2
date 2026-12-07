# A reschedule request for one lesson can offer several times (spec, "Decisions from the plan review",
# 7 Dec 2026); the other side picks one. A request that offers one time has no rows here: its time is
# its new_starts_at and new_ends_at, as before.
class CreateRescheduleRequestTimes < ActiveRecord::Migration[8.1]
  def change
    create_table :reschedule_request_times, id: :uuid do |t|
      t.references :reschedule_request, type: :uuid, null: false, foreign_key: true, index: false
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.timestamps
    end
    add_index :reschedule_request_times, %i[reschedule_request_id starts_at], unique: true,
                                                                              name: "index_reschedule_request_times_on_request_and_start"
  end
end
