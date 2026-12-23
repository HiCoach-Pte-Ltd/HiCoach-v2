# When a refund was last heard to have failed: that day's comparison with Airwallex's list asks whether money that left
# for it came back (Payments::CompareBooks). It was only written down when staff sent the refund again (sent_again_at).
class AddFailedAtToCardRefunds < ActiveRecord::Migration[8.1]
  def change
    rename_column :card_refunds, :sent_again_at, :failed_at
    reversible { |to| to.up { execute "UPDATE card_refunds SET failed_at = updated_at WHERE status = 'failed'" } }
  end
end
