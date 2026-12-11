# Gives the open places of full classes to the first in line on their waiting lists
# (GroupClasses::GivePlaces). Asked for as soon as a place opens, with the class; and every 10
# minutes for every class with a list, for whatever that missed: Airwallex was down, or a weekly
# class's new week has space because someone is away.
class GiveClassPlacesJob < ApplicationJob
  queue_as :default

  def perform(group_class_id = nil)
    now = Time.current
    return give(GroupClass.find_by(id: group_class_id), now) if group_class_id

    GroupClasses::GivePlaces.clear_stale(now: now)
    GroupClass.where(status: "open").where("starts_at > ?", now)
              .where(id: GroupClassWait.waiting.select(:group_class_id)).find_each { give(_1, now) }
    GroupClassSeries.where(id: GroupClassWait.waiting.select(:group_class_series_id)).find_each { give(_1.class_to_show(now), now) }
  end

  private

  def give(group_class, now) = (GroupClasses::GivePlaces.new(group_class, now: now).call if group_class)
end
