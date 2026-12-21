# Something booked keeps the fee in force at the moment it was made (Joshua, 21 Dec 2026: "A new fee applies
# only to lessons and packages booked after the change"). It is set once, when the record is new, and never
# again: a lesson that is moved, accepted late, cancelled, disputed or charged weeks later still has it, and
# so does a package whose credit is used, paid back or expires months on. A lesson a weekly lesson makes is
# new when it is made, and a renewal is a new purchase, so each takes the fee of its own day.
#
# The database refuses a row without one, so a row written past this (insert_all, the v1 import) must say
# which fee it has.
module HasFee
  extend ActiveSupport::Concern

  included do
    belongs_to :fee
    attr_readonly :fee_id
    after_initialize { self.fee_id ||= Fees.now.id if new_record? }

    # A list of lessons reads the fee of each: Fees.find reads a fee once for the process, not once a lesson.
    define_method(:fee) { Fees.find(fee_id) }
  end
end
