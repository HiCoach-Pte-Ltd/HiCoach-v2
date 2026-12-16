module Explore
  # The group classes in Find a coach (spec, "Find a coach, 14 Dec 2026", group classes): the "Anyone" classes of
  # the coaches in Find a coach (Listed), for the sport picked, each as the coach's booking page shows it
  # (GroupClasses::Listed: hidden classes left out, a full class says so, someone in it reads "Your place is
  # booked"), with the coach's name. One answer for hicoach.app's page and the app's screen.
  #
  # The order: with an area, the nearest first, measured to the class's own place while Google's position for it
  # is kept, else to where the coach's trips start; a class with neither comes after the others. Without an area,
  # or between classes as near, the soonest first. A row never says a distance or where the trips start.
  module Classes
    Row = Data.define(:item, :coach_name, :coach_slug)

    # shortcut: every class of every listed coach is read and none is paged, fine for v1's 58 coaches;
    # page them, as Search pages the coaches, once a sport has more classes than a screen holds.
    def self.call(user, sport: nil, area: nil, now: Time.current)
      area = Areas.find(area)
      classes = Listed.coaches(now: now).flat_map { GroupClasses::Listed.classes(_1, user, now: now) }
      classes = classes.select { Sports.key(_1.sport) == sport.to_s } if sport.present?
      classes.sort_by { order_key(_1, area, now) }.map do |group_class|
        coach = group_class.coach_profile
        Row.new(item: GroupClasses::Listed.item(GroupClasses::Page.new(group_class, user, now: now)),
                coach_name: coach.user.name, coach_slug: coach.slug)
      end
    end

    def self.order_key(group_class, area, now)
      return [ 0, 0, group_class.starts_at ] unless area

      km = [ group_class.place, group_class.coach_profile.trips_start_place ].compact.find { _1.position?(now) }
                                                                            &.then { Areas.km(area, _1.latitude, _1.longitude) }
      [ km ? 0 : 1, km || 0, group_class.starts_at ]
    end
    private_class_method :order_key
  end
end
