# The waiting list of a full group class (spec, "The waiting list", Joshua, 11 Dec 2026): one row for
# each learner in line, for a one-off class or for a weekly class as a whole.
# group_class_places.free_until: a place given from the list can be given up free until then.
class CreateGroupClassWaits < ActiveRecord::Migration[8.1]
  def change
    create_table :group_class_waits, id: :uuid do |t|
      t.references :group_class, type: :uuid, foreign_key: true
      t.references :group_class_series, type: :uuid, foreign_key: true
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :status, null: false, default: "waiting"
      t.datetime :ended_at
      t.timestamps
      t.index %i[group_class_id learner_id], unique: true, where: "status = 'waiting'", name: "index_group_class_waits_on_class_and_learner"
      t.index %i[group_class_series_id learner_id], unique: true, where: "status = 'waiting'", name: "index_group_class_waits_on_series_and_learner"
    end
    add_column :group_class_places, :free_until, :datetime
  end
end
