# Gives the open places of full classes to their waiting lists, or tells of them
# (GroupClasses::GivePlaces). Asked for as soon as a place opens, with the class; and every 10
# minutes for every class with a list, for whatever that missed: Airwallex was down, or automatic
# joining stopped with a place still open. That run also tells whoever waited and got none (GroupClasses::WaitedInVain). In it a class that fails is reported, and the rest still get theirs.
class GiveClassPlacesJob < ApplicationJob
  include KeepsFailures

  queue_as :default

  def perform(group_class_id = nil)
    now = Time.current
    return give(GroupClass.find_by(id: group_class_id), now) if group_class_id

    GroupClasses::GivePlaces.clear_stale(now: now)
    GroupClass.where(status: "open").where("starts_at > ?", now)
              .where(id: GroupClassWait.waiting.select(:group_class_id)).find_each do |group_class|
      take_up("GroupClass #{group_class.id}")
      give(group_class, now)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { places_not_given: "GroupClass #{group_class.id}" })
    end
    GroupClasses::WaitedInVain.call(now: now)
  end

  private

  def give(group_class, now) = (GroupClasses::GivePlaces.new(group_class, now: now).call if group_class)
end
