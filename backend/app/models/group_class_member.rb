# A student in a weekly group class: who learns and who pays. A member has a place
# (GroupClassPlace) in every week's class, those made already and those made later.
#
# pays_monthly: a month they paid before monthly payments were taken out is still running
# (GroupClasses::Subscriptions clears it once none is). leaves_on: they cancelled the entire series,
# and keep their place up to this day, the end of the month they have paid for; Subscriptions then ends it.
class GroupClassMember < ApplicationRecord
  STATUSES = %w[confirmed cancelled].freeze

  belongs_to :group_class_series
  belongs_to :learner
  belongs_to :payer, class_name: "User"

  validates :status, inclusion: { in: STATUSES }
  validates :learner_id, uniqueness: { scope: :group_class_series_id }

  scope :confirmed, -> { where(status: "confirmed") }
  scope :monthly, -> { confirmed.where(pays_monthly: true) }

  # Whether they come to the class on that date.
  def there_on?(date) = leaves_on.nil? || date <= leaves_on

  # Someone left the weekly class: the first on its waiting list gets a place every week.
  after_update_commit do
    group_class = group_class_series.class_to_show(Time.current) if saved_change_to_status? && status == "cancelled"
    GroupClasses::WaitingList.place_opened(group_class) if group_class
  end
end
