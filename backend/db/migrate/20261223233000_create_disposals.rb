# The proof that each daily clean-up ran: what kind of data was deleted, and how many (Disposal).
class CreateDisposals < ActiveRecord::Migration[8.1]
  def change
    create_table :disposals, id: :uuid do |t|
      t.string :kind, null: false
      t.integer :deleted, null: false
      t.datetime :created_at, null: false, index: true
    end
  end
end
