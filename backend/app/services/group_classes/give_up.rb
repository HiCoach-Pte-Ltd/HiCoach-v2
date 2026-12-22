module GroupClasses
  # A student gives up places: by leaving (Leave), or for a holiday (StudentHolidays::Set). Each is free
  # or charged by how late it is (LateCancel).
  #
  # When the student started the class (GroupClass#started_by), it is cancelled for everyone (spec, "A
  # student starts a class", Joshua, 8 and 11 Dec 2026): the others are told once and pay nothing, and
  # the one who started it pays for their own place only when it is late, taken at once because the
  # class isn't happening (ClassPaymentsJob). Run it inside the coach's lock.
  module GiveUp
    # free: never charged. whole: the weekly class the student started, when they cancel all of it: every
    # week still to come is cancelled, those they have no place in too.
    # by: as LateCancel.give_up has it.
    def self.call(places, now:, free: false, whole: nil, by: nil)
      places.each { LateCancel.give_up(_1, now: now, free: free, by: by) }
      if whole
        whole.update!(status: "cancelled")
        return cancel(whole.group_classes.where(status: "open").where("starts_at > ?", now).to_a, places, now, every_week: true)
      end

      places.select(&:starter?).group_by { _1.group_class.group_class_series_id || _1.group_class_id }.each_value do |mine|
        cancel(mine.map(&:group_class), mine, now)
      end
    end

    def self.cancel(classes, mine, now, every_week: false)
      Close.call(classes, reason: "starter", now: now, every_week: every_week, except: mine)
      # Someone else who cancelled late pays nothing after all.
      GroupClassPlace.late.where(group_class: classes).where.not(id: mine).find_each { _1.update!(late_charge_cents: nil, still_counts: nil) }
    end
    private_class_method :cancel
  end
end
