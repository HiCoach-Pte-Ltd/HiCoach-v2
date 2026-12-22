# HiCoach's fee can change (Joshua, 21 Dec 2026; spec, "Changing the fee"). Each row of fees is the fee from
# one day on. A lesson, a group class and a package purchase each keep the fee in force when they were made
# (fee_id, HasFee), so a change never reaches what was booked before it.
#
# Everything that exists today gets the first row: the fee HiCoach started with (3.6% + S$1, and on a package
# 3.6% + S$0.50 + S$0.50 an hour; the same numbers as Fees::FIRST), from before anything was booked. So no
# figure of theirs moves.
class CreateFees < ActiveRecord::Migration[8.1]
  TABLES = %i[lessons group_classes package_purchases].freeze

  def up
    create_table :fees, id: :uuid do |t|
      t.integer :percent_hundredths, null: false
      t.integer :flat_cents, null: false
      t.integer :package_flat_cents, null: false
      t.integer :package_hour_cents, null: false
      t.datetime :starts_at, null: false
      t.references :entered_by, type: :uuid, index: false, foreign_key: { to_table: :users }
      t.datetime :cancelled_at
      t.references :cancelled_by, type: :uuid, index: false, foreign_key: { to_table: :users }
      t.timestamps
      # One fee from any one moment on; a cancelled change leaves its moment free.
      t.index :starts_at, unique: true, where: "cancelled_at IS NULL", name: "index_fees_on_starts_at_kept"
      t.check_constraint "percent_hundredths >= 0 AND flat_cents >= 0 AND package_flat_cents >= 0 AND package_hour_cents >= 0",
                         name: "fees_not_negative"
    end

    id = select_value(<<~SQL.squish)
      INSERT INTO fees (percent_hundredths, flat_cents, package_flat_cents, package_hour_cents, starts_at, created_at, updated_at)
      VALUES (360, 100, 50, 50, '2000-01-01 00:00:00', now(), now()) RETURNING id
    SQL
    TABLES.each do |table|
      add_reference table, :fee, type: :uuid, index: false, foreign_key: true
      execute("UPDATE #{table} SET fee_id = #{quote(id)}")
      change_column_null table, :fee_id, false
    end
  end

  def down
    TABLES.each { remove_reference _1, :fee, foreign_key: true }
    drop_table :fees
  end
end
