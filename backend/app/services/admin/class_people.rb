module Admin
  # Who is in a group class and who is in line for it, with each place's money, for the class's page in the admin
  # panel. Read only. Someone who gave a place up for free, with no money left on it, is only in the class's history.
  class ClassPeople
    Place = Data.define(:learner, :payer, :standing, :money)
    Wait = Data.define(:learner, :payer, :way, :since)

    def initialize(group_class, now:)
      @group_class = group_class
      @now = now
    end

    def places
      @places ||= @group_class.places.includes(:group_class, :learner, :payer, *ClassPlaceMoney::RECORDS).order(:created_at, :id).filter_map do |place|
        money = ClassPlaceMoney.new(place).lines
        next if place.status == "cancelled" && !place.late? && !lost?(place) && money.empty?

        Place.new(learner: place.learner, payer: place.payer, standing: standing(place), money: money)
      end
    end

    # First in line first. Once the class has started, or won't happen, there is no place to wait for.
    def waiting
      return [] unless @group_class.to_come?(@now)

      GroupClasses::WaitingList.waits(@group_class).includes(:learner, :payer).in_line.map do |wait|
        Wait.new(learner: wait.learner, payer: wait.payer, way: GroupClasses::Details::WAY_LINES.fetch(wait.way), since: wait.created_at)
      end
    end

    private

    def lost?(place) = GroupClassPlace::LOST.include?(place.cancelled_reason)

    def standing(place)
      return "Gave the place up late" if place.late?
      return "Lost the place: Airwallex couldn't be reached to hold the money" if place.cancelled_reason == "out_of_reach"
      return "Lost the place: the payment wasn't approved with the bank in time" if place.cancelled_reason == "not_approved"
      return "Lost the place: the money couldn't be held" if lost?(place)

      DisputeEvidence::PLACE_STATUSES.fetch(place.status)
    end
  end
end
