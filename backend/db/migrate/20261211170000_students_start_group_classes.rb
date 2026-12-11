# A student starts a group class when booking a time (spec, "A student starts a class", Joshua, 8 and
# 11 Dec 2026).
class StudentsStartGroupClasses < ActiveRecord::Migration[8.1]
  def change
    # The booking, or the weekly request, that asks for the class: the coach's rates by class size up to
    # the size asked for (empty for a lesson), and the class it became once the coach accepted.
    add_column :lessons, :class_rates, :jsonb, null: false, default: {}
    add_reference :lessons, :group_class, type: :uuid, foreign_key: true
    add_column :recurring_series, :class_rates, :jsonb, null: false, default: {}
    add_reference :recurring_series, :group_class_series, type: :uuid, foreign_key: true

    # The class: who started it, and the distance charge its students split.
    %i[group_classes group_class_series].each do |table|
      add_reference table, :started_by, type: :uuid, foreign_key: { to_table: :learners }
      add_column table, :surcharge_cents, :integer, null: false, default: 0
      add_column table, :surcharge_km, :integer
      add_column table, :surcharge_when_no_trip, :boolean, null: false, default: false
    end
  end
end
