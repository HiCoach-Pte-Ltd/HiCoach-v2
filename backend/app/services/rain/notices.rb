module Rain
  # Tells the coach it rained near a lesson's place in the last hour (spec, "Rain notice", Joshua,
  # 11 Dec 2026): once for each lesson or class, the first time the rain check says so in the hour
  # before it starts. A class counts once a student is in it.
  #
  # The notice is recorded as a Notification, for push to send once that is built. Until then the
  # coach app shows it over any screen while it is open (open_for, on GET /api/v1/coach/requests).
  class Notices
    KIND = "rain_before_lesson".freeze

    # Run by RefreshRainJob, after the readings.
    def self.record(now:)
      events = [ Lesson.where(status: STATUSES), GroupClass.with_students ].flat_map do |scope|
        scope.where.not(place_id: nil).where("starts_at > ? AND starts_at <= ?", now, now + CHECK_AHEAD).to_a
      end
      cards = Cards.new(events, now: now).cards
      events.each do |event|
        next unless cards.dig(event.id, :check, :rained)

        # Two runs at once (the timer's and one a card asked for) must not both tell the coach.
        CoachLock.with(event.coach_profile) { tell(event) unless about(event).exists? }
      end
    end

    # What the app shows now, the soonest lesson first. A notice is over once the coach has closed it,
    # the lesson has started, been moved or called off, or the rain is more than an hour ago.
    def self.open_for(coach_profile, now:)
      notices = coach_profile.user.notifications.where(kind: KIND, read_at: nil, created_at: (now - 2 * CHECK_AHEAD)..)
                             .includes(lesson: %i[learner payer]).to_a
      classes = GroupClass.where(id: notices.filter_map { _1.data["group_class_id"] }).index_by(&:id)
      events = notices.index_with { _1.lesson || classes[_1.data["group_class_id"]] }
                      .select { |notice, event| event && event.starts_at > now && starts(event) == notice.data["starts_at"] }
      cards = Cards.for(events.values, now: now)
      events.sort_by { |_, event| event.starts_at }.filter_map do |notice, event|
        check = cards.dig(event.id, :check)
        next unless check&.fetch(:rained)

        { id: notice.id, title: check[:line], line: Copy.rain_notice_line(event), lesson_id: notice.lesson_id,
          group_class_id: notice.data["group_class_id"], ask: check[:ask] }
      end
    end

    def self.tell(event)
      lesson = event if event.is_a?(Lesson)
      Notify.record(user: event.coach_profile.user, kind: KIND, lesson: lesson,
                    data: { group_class_id: (event.id unless lesson), starts_at: starts(event) }.compact)
    end

    # The notices already sent about this lesson or class, at the time it starts now.
    def self.about(event)
      sent = Notification.where(user: event.coach_profile.user, kind: KIND).where("data->>'starts_at' = ?", starts(event))
      event.is_a?(Lesson) ? sent.where(lesson: event) : sent.where("data->>'group_class_id' = ?", event.id)
    end

    def self.starts(event) = event.starts_at.in_time_zone.iso8601
    private_class_method :tell, :about, :starts
  end
end
