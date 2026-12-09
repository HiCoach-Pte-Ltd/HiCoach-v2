# The credit a student has (spec, "Charging and credits" and "Lesson packages"). A batch is credit
# added in one go: bought in a package, or given back after weather or a waiver. It belongs to the
# login that pays, with one coach, for one sport, and has its own last day. A use is the part of a
# batch that one lesson takes.
#
# Until now a lesson only wrote down how much credit it used (lessons.reserved_credit_minutes), and
# a weekly lesson passed its own number on to each week. With a real record each week reserves from
# what the payer has, so the weekly lesson's number goes.
class CreateCreditBatchesAndUses < ActiveRecord::Migration[8.1]
  def change
    create_table :credit_batches, id: :uuid do |t|
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      # The lesson the credit was given back for; nil for credit that was bought.
      t.references :lesson, type: :uuid, foreign_key: true
      t.string :source, null: false
      t.integer :minutes, null: false
      t.datetime :added_at, null: false
      # The last day (in Singapore) the credit can be booked with.
      t.date :expires_on, null: false
      t.timestamps
      t.index %i[lesson_id source], unique: true, name: "index_credit_batches_on_lesson_and_source"
    end

    create_table :credit_uses, id: :uuid do |t|
      t.references :credit_batch, type: :uuid, null: false, foreign_key: true
      t.references :lesson, type: :uuid, null: false, foreign_key: true
      t.integer :minutes, null: false
      t.string :status, null: false, default: "reserved"
      t.timestamps
      t.index %i[credit_batch_id lesson_id], unique: true, name: "index_credit_uses_on_batch_and_lesson"
    end

    remove_column :recurring_series, :reserved_credit_minutes, :integer, null: false, default: 0
  end
end
