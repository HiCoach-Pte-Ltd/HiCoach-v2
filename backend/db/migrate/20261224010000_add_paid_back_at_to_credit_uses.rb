# When the money for this part of a lesson's credit went back to the student of a removed coach (Packages::PayBack).
class AddPaidBackAtToCreditUses < ActiveRecord::Migration[8.1]
  def change
    add_column :credit_uses, :paid_back_at, :datetime
  end
end
