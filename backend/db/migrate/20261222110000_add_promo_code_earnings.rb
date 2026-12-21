# HiCoach's part of a lesson booked with one of HiCoach's own promo codes (spec, "Promo codes", rules 8, 10
# and 17; slice 11, piece 13) is a coach earning with the source promo_code. A lesson has at most one, so a
# job that runs twice never pays it twice.
class AddPromoCodeEarnings < ActiveRecord::Migration[8.1]
  def change
    add_index :coach_earnings, :lesson_id, unique: true, where: "source = 'promo_code'", name: "index_coach_earnings_one_promo_code_per_lesson"
  end
end
