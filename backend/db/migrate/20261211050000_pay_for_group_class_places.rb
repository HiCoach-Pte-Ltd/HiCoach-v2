# Paying per class (Joshua, 11 Dec 2026): a card payment, a coach's earning and an unpaid charge can
# be for a student's place in a group class instead of for a lesson.
#
# group_class_places.cancelled_reason: "card" when the place was given up because its payment
# couldn't be held, else null. group_classes.settled_at: when the class was charged for after its
# end. Classes that ended before this have nothing to charge, so they count as settled.
class PayForGroupClassPlaces < ActiveRecord::Migration[8.1]
  def change
    change_column_null :card_payments, :lesson_id, true
    add_reference :card_payments, :group_class_place, type: :uuid, foreign_key: true
    add_index :card_payments, :group_class_place_id, unique: true, name: "index_card_payments_on_open_class_place",
                                                     where: "status IN ('starting', 'held', 'needs_action')"
    add_reference :coach_earnings, :group_class_place, type: :uuid, foreign_key: true
    change_column_null :unpaid_charges, :lesson_id, true
    add_reference :unpaid_charges, :group_class_place, type: :uuid, foreign_key: true, index: { unique: true }
    add_column :group_class_places, :cancelled_reason, :string
    add_column :group_classes, :settled_at, :datetime
    reversible do |dir|
      dir.up { execute "UPDATE group_classes SET settled_at = ends_at WHERE ends_at <= (NOW() AT TIME ZONE 'UTC')" }
    end
  end
end
