require "test_helper"
require "support/at_once"

# Not decided: a renewal is tried once ("Auto-renew"). Here the one try is on a card its owner has just replaced.
class RenewalNewCardTest < ActiveSupport::TestCase
  include AtOnce

  test "Ann replaces her card as the bank is asked for the renewal: the new card pays, and it goes on renewing" do
    hours = package(2, 16_000)
    bought = buy(@ann, hours, renew: true)
    workers = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    ask(@ann, "2027-01-08 10:00")
    accept(@ann, "2027-01-08 10:00")
    ActiveJob::Base.queue_adapter = workers
    assert_equal 1, PackagePurchase.paid.count
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)

    as_the_card_is_held(-> { RenewPackageJob.perform_now(bought.id) }, -> { Student::CardPage.save(ann, intent_id: setup, now: now) })

    renewal = PackagePurchase.find_by!(renewed_from: bought)
    assert_equal [ "paid", true, 0 ], [ renewal.status, bought.reload.auto_renew, Notification.where(user: @ann, kind: "package_renewal_declined").count ]
  end
end
