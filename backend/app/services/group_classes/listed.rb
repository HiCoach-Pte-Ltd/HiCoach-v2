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
      classes(coach_profile, user, now: now).map { item(Page.new(_1, user, now: now)) }
    end

    # The classes themselves, soonest first: Explore::Classes lists them across coaches.
    def self.classes(coach_profile, user, now:)
      hidden = user ? Hiding.from(user, coach_profile) : GroupClassHiding.none
      one_offs = coach_profile.group_classes.where(group_class_series_id: nil, listed: true, status: "open").where("starts_at > ?", now)
                              .where.not(id: hidden.where.not(group_class_id: nil).select(:group_class_id))
                              .includes(:sport, coach_profile: :user).to_a
      weekly = coach_profile.group_class_series.where(listed: true)
                            .where.not(id: hidden.where.not(group_class_series_id: nil).select(:group_class_series_id))
                            .filter_map { _1.class_to_show(now) }.select { _1.to_come?(now) }
      (one_offs + weekly).sort_by(&:starts_at)
    end

    def self.item(page)
      group_class = page.group_class
      Item.new(title: group_class.shown_title, when_line: "#{Share.time_of(group_class).upcase_first} · #{Copy.duration(group_class.duration_minutes)}",
               location_name: group_class.location_name, places_line: places_line(page), price_line: page.price_line,
               first_line: ("What you need first: #{page.prerequisite}" if page.prerequisite), path: "/g/#{group_class.shared_code}")
    end

    def self.places_line(page)
      return page.title if %i[joined waiting].include?(page.state)
      return "#{page.spaces_left} of #{page.group_class.capacity} places left" if page.can_join?

      page.can_wait? ? "Full. You can join the waiting list." : "Full"
    end
    private_class_method :places_line
  end
end
