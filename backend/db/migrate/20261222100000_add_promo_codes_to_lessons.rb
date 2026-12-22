# A promo code on a lesson (spec, "Promo codes", rules 3, 4, 14, 15; slice 11, piece 13). The lesson keeps the
# code it was booked with, and so does a weekly lesson, which passes it to the lessons it makes while the
# code's weeks last. A use knows what it was booked for, so it is given back when that is declined, lapses or
# is cancelled free.
class AddPromoCodesToLessons < ActiveRecord::Migration[8.1]
  def change
    add_reference :lessons, :promo_code, type: :uuid, foreign_key: true, index: { where: "promo_code_id IS NOT NULL" }
    add_reference :recurring_series, :promo_code, type: :uuid, foreign_key: true, index: { where: "promo_code_id IS NOT NULL" }
    add_reference :promo_code_uses, :lesson, type: :uuid, foreign_key: true, index: { unique: true, where: "lesson_id IS NOT NULL" }
    add_reference :promo_code_uses, :recurring_series, type: :uuid, foreign_key: true,
                                                       index: { unique: true, where: "recurring_series_id IS NOT NULL" }
  end
end
