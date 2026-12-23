# The package an hour that came back when the coach cancelled was first bought with (Packages::Kept). A lesson can give back
# hours of more than one package, each as credit of its own.
class AddKeptFromToCreditBatches < ActiveRecord::Migration[8.1]
  def change
    add_reference :credit_batches, :kept_from, type: :uuid, foreign_key: { to_table: :package_purchases }
    add_index :credit_batches, [ :lesson_id, :kept_from_id ], unique: true, where: "kept_from_id IS NOT NULL"
    remove_index :credit_batches, [ :lesson_id, :source ], unique: true, name: "index_credit_batches_on_lesson_and_source"
    add_index :credit_batches, [ :lesson_id, :source ], unique: true, where: "kept_from_id IS NULL", name: "index_credit_batches_on_lesson_and_source"
  end
end
