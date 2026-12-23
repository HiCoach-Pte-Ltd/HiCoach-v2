# What the payer could still book with, with the lesson's coach in its sport, right after the lesson's credit was used,
# went back or was given back (Joshua, 23 Dec 2026: "1 credit used, 9 left"). Null until then, and for a lesson from
# before this column or from the old app, whose balance then isn't known. Only read to be shown (Student::PaymentLine,
# Coach::LessonDetailLines); what can be booked with is always worked out from the credit itself (Credits.balance).
class AddCreditLeftMinutesToLessons < ActiveRecord::Migration[8.0]
  def change
    add_column :lessons, :credit_left_minutes, :integer
  end
end
