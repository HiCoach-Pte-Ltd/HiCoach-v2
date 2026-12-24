module GroupClasses
  # The group classes on a coach's booking page (spec, "Who can find a class", Joshua, 11 Dec 2026):
  # every class the coach opened to "Anyone" that is still to come, soonest first, a weekly class once
  # with its next week. A class hidden from this login is left out (Hiding). It says how many places
  # are left, and never who is in it.
  module Listed
    #   when_line    "Wed 16 Dec, 8:00 am · 1 h 30 min", or "Every Wednesday, 8:00 am · 1 h 30 min"
    #   places_line  "2 of 4 places left", "Full. You can join the waiting list.", "Full", or for someone
    #                in it "Your place is booked"
    #   price_line   "Each student pays S$90 with 2 in the class, S$75 with 3 or S$82.50 with 4."
    #   first_line   "What you need first: Can hit 10 rallies in a row", or nil
    Item = Data.define(:title, :when_line, :location_name, :places_line, :price_line, :first_line, :path) do
      # As the app's rows read it (Find a coach and the booking screen). web_url is the class's hicoach.app
      # page, which the app opens as its own class screen.
      def row = to_h.except(:path).merge(web_url: WebAddress.url(path.delete_prefix("/")))
    end

    def self.call(coach_profile, user, now:)
      items(classes([ coach_profile ], user, now: now), user, now: now)
    end

    # The classes themselves, coach by coach, each coach's soonest first: Explore::Classes lists them across coaches.
    def self.classes(coaches, user, now:)
      to_come = GroupClass.where(status: "open").where("starts_at > ?", now).includes(:sport, :place, :group_class_series, coach_profile: :user)
      one_offs = to_come.where(coach_profile: coaches, group_class_series_id: nil, listed: true)
      # The next week of each weekly class (GroupClassSeries#class_to_show).
      weekly = to_come.where(group_class_series_id: GroupClassSeries.where(coach_profile: coaches, listed: true).select(:id))
                      .select("DISTINCT ON (group_classes.group_class_series_id) group_classes.*").order(:group_class_series_id, :starts_at)
      hidden = user ? Hiding.hidden_ids(user, coaches) : []
      by_coach = (one_offs + weekly).reject { hidden.include?(_1.group_class_series_id || _1.id) }.group_by(&:coach_profile_id)
      coaches.flat_map { by_coach.fetch(_1.id, []).sort_by(&:starts_at) }
    end

    def self.items(classes, user, now:)
      reads = PageReads.new(classes, user)
      classes.map { item(Page.new(_1, user, now: now, reads: reads)) }
    end

    def self.item(page)
      group_class = page.group_class
      Item.new(title: group_class.every_week_title, when_line: "#{Share.time_of(group_class).upcase_first} · #{Copy.duration(group_class.duration_minutes)}",
               location_name: group_class.location_name, places_line: places_line(page), price_line: page.price_line,
               first_line: ("What you need first: #{page.prerequisite}" if page.prerequisite), path: "/g/#{group_class.shared_code}")
    end

    def self.places_line(page)
      return page.title if %i[joined waiting].include?(page.state)
      return "#{page.spaces_left} of #{page.group_class.capacity} places left" if page.can_join?

      page.can_wait? ? "Full. You can join the waiting list." : "Full"
    end
    private_class_method :item, :places_line
  end
end
