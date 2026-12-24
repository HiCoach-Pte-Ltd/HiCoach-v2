# A weekly class's new price or place that its students were told of and that hasn't started yet
# (GroupClasses::ChangeTerms): from next_on. What doesn't change stays empty.
class AddNextTermsToGroupClassSeries < ActiveRecord::Migration[8.1]
  def change
    change_table :group_class_series, bulk: true do |t|
      t.date :next_on
      t.jsonb :next_rates
      t.string :next_location_name
      t.uuid :next_place_id
      t.string :next_location_detail
    end
  end
end
