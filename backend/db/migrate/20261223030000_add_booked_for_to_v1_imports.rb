# The start of a lesson that came over as booked, as it was at the import; it never changes (Payments::CardGrace).
class AddBookedForToV1Imports < ActiveRecord::Migration[8.1]
  def change
    add_column :v1_imports, :booked_for, :datetime
    add_index :v1_imports, :v2_id, where: "booked_for IS NOT NULL", name: "index_v1_imports_on_booked_lesson"
  end
end
