# Promo codes (spec, "Promo codes", the rules of 21 Dec 2026; slice 11, piece 11). A code is a coach's own
# (coach_profile set: the coach bears the discount) or HiCoach's (coach_profile empty: HiCoach bears it). It
# takes a percentage or an amount off, never both (rule 1). A use is one login's, counted when the request is
# sent and given back when the request is declined or lapses or the lesson is cancelled free (rules 13, 14).
class CreatePromoCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :promo_codes, id: :uuid do |t|
      t.string :code, null: false
      t.references :coach_profile, type: :uuid, foreign_key: true, index: false
      t.integer :percent_off
      t.integer :amount_off_cents
      # Whether it also works on the coach's packages (rule 18). Never for a HiCoach code (rules 6, 7).
      t.boolean :packages, null: false, default: false
      # How many weeks of a weekly lesson it comes off, counted from the first lesson (rule 4): 1 is the first
      # lesson only; empty is every lesson.
      t.integer :weekly_weeks
      # A HiCoach code's limits; an empty list or an empty value is no limit.
      t.uuid :only_coach_ids, array: true, null: false, default: []
      t.uuid :only_sport_ids, array: true, null: false, default: []
      t.date :lessons_from
      t.date :lessons_to
      t.integer :from_minute
      t.integer :to_minute
      t.integer :max_uses
      t.date :ends_on
      t.datetime :stopped_at
      t.references :created_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :promo_codes, :code, unique: true, where: "coach_profile_id IS NULL", name: "index_promo_codes_on_hicoach_code"
    add_index :promo_codes, %i[coach_profile_id code], unique: true, where: "coach_profile_id IS NOT NULL"
    # The word as PromoCodes::WORD keeps it: Find matches nothing else.
    add_check_constraint :promo_codes, "code ~ '^[A-Z0-9]{4,20}$'", name: "promo_codes_word"
    add_check_constraint :promo_codes, "(percent_off IS NULL) <> (amount_off_cents IS NULL)", name: "promo_codes_one_discount"
    add_check_constraint :promo_codes, "percent_off BETWEEN 1 AND 100", name: "promo_codes_percent"
    add_check_constraint :promo_codes, "amount_off_cents > 0", name: "promo_codes_amount"

    create_table :promo_code_uses, id: :uuid do |t|
      t.references :promo_code, type: :uuid, null: false, foreign_key: true, index: false
      t.references :user, type: :uuid, null: false, foreign_key: true
      t.datetime :given_back_at
      t.timestamps
    end
    # Once for each login (rule 13); a use given back frees the code for that login again.
    add_index :promo_code_uses, %i[promo_code_id user_id], unique: true, where: "given_back_at IS NULL",
                                                           name: "index_promo_code_uses_once_a_login"
    add_index :promo_code_uses, :promo_code_id
  end
end
