# Whether a class was held, as its coach told staff (GroupClasses::WasHeld): nil until somebody asked.
class AddSaidHeldToGroupClasses < ActiveRecord::Migration[8.1]
  def change
    change_table :group_classes, bulk: true do |t|
      t.boolean :said_held
      t.datetime :said_held_at
      t.references :said_held_by, type: :uuid, foreign_key: { to_table: :users }
    end
  end
end
