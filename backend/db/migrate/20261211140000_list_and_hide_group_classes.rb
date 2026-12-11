# Who can find a group class (spec, "Paying for a class, the waiting list, finding a class and
# subscriptions", Joshua, 11 Dec 2026). listed: "Anyone" can find it, on the coach's booking page;
# otherwise only people with the link. group_class_hidings: one row for each student a class is
# hidden from, for a one-off class or for a weekly class as a whole.
class ListAndHideGroupClasses < ActiveRecord::Migration[8.1]
  def change
    add_column :group_classes, :listed, :boolean, null: false, default: false
    add_column :group_class_series, :listed, :boolean, null: false, default: false
    create_table :group_class_hidings, id: :uuid do |t|
      t.references :group_class, type: :uuid, foreign_key: true
      t.references :group_class_series, type: :uuid, foreign_key: true
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.timestamps
      t.index %i[group_class_id learner_id], unique: true, name: "index_group_class_hidings_on_class_and_learner"
      t.index %i[group_class_series_id learner_id], unique: true, name: "index_group_class_hidings_on_series_and_learner"
    end
  end
end
