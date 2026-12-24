# The disagreement a package's money went back for: the coach had left, so the lesson's credit went back as money
# (Disagreements::GiveBack). Nil for any other refund.
class AddDisagreementToCardRefunds < ActiveRecord::Migration[8.1]
  def change
    add_reference :card_refunds, :disagreement, type: :uuid, foreign_key: true
  end
end
