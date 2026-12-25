module Reminders
  # The words of one reminder push, for everything due to one person in one run (spec, "Slice 8's
  # choices": one push per person, "3 requests are waiting for your answer", naming the soonest). One
  # form for one thing or several, so a reminder never reads like the request's first notice:
  #   "A request is waiting for your answer"   "Booking request for Priya's lesson on Tue 15 Dec, 6:00 pm."
  #   "3 requests are waiting for your answer" "The soonest: booking request for Priya's lesson on ..."
  # A coach's is an alarm in "Requests and alarms" and opens Requests; a student's or parent's is an
  # ordinary notice in "Reminders" and opens the soonest thing: its lesson, or a lesson link's page.
  module Words
    KIND = "reminder".freeze

    def self.message(things, user)
      soonest = things.min_by { [ _1.soonest_at, _1.made_at ] }
      count = things.size
      title = count == 1 ? "A request is waiting for your answer" : "#{count} requests are waiting for your answer"
      coach = soonest.coach?
      what = coach ? label(soonest, user) { user.coach_profile.short_name(_1) } : label(soonest, user)
      body = count == 1 ? "#{what.upcase_first}." : "The soonest: #{what}."
      Push::Message.new(kind: KIND, title: title, body: body, address: coach ? Push::Words::REQUESTS : address(soonest),
                        alarm: coach, channel: coach ? "requests" : "reminders", expires_at: soonest.runs_out_at)
    end

    # The words once more when the push goes (ReminderPushJob), from the things' [kind, record id]
    # pairs, for those of them still waiting on user; nil when none is.
    def self.again(user, about, now: Time.current)
      only = about.group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
      things = Waiting.new(now: now, only: only).things.select { _1.user_id == user.id && about.include?([ _1.kind, _1.record_id ]) }
      message(things, user) if things.any?
    end

    # What the thing is, as the coach's Requests or the student's Home names it: "booking request for
    # Priya's lesson on Tue 15 Dec, 6:00 pm". The admin panel's "Phone notices" lists these too, with whole names;
    # a block says what else to call the student.
    def self.label(thing, user, &name)
      name ||= :itself.to_proc
      record = thing.record
      case thing.kind
      when "booking" then "booking request for #{lesson_of(record, &name)}"
      when "series" then "weekly lesson request from #{name.(record.learner.name)}, from #{Copy.day_time(record.first_starts_at)}"
      when "reschedule" then "request to move #{lesson_of(record.lesson, &name)}"
      when "weather" then "weather report for #{record.lesson ? lesson_of(record.lesson, &name) : class_of(record.occasion)}"
      when "no_show" then "no-show report for #{record.lesson ? lesson_of(record.lesson, &name) : place_of(record.group_class_place, &name)}"
      when "lost_hold" then "payment not held for #{lesson_of(record.lesson, &name)}"
      when "late_cancel"
        "late cancellation of #{place_of(record, &name)}"
      when "link"
        "#{coach_first(record)}'s #{'weekly ' if record.recurring_series_id}lesson to accept, #{Copy.day_time(thing.lesson_at)}"
      when "move" then "#{coach_first(record.lesson)}'s request to move #{Emails.whose(record.lesson.learner, user)} lesson on " \
                       "#{Copy.day_time(record.lesson.starts_at)}"
      end
    end

    # A student's: the lesson's screen, or the link's page (which the app opens on its own screen).
    def self.address(thing)
      thing.kind == "link" ? thing.record.url : "/my/lessons/#{thing.record.lesson_id}"
    end

    def self.lesson_of(lesson, &name) = "#{name.(lesson.learner.name)}'s lesson on #{Copy.day_time(lesson.starts_at)}"
    def self.place_of(place, &name) = "#{name.(place.learner.name)}'s place in #{class_of(place.group_class)}"
    def self.class_of(group_class) = "#{group_class.shown_title} on #{Copy.day_time(group_class.starts_at)}"
    # The coach of a lesson or a lesson link.
    def self.coach_first(record) = Copy.first_name(record.coach_profile.user.name)
    private_class_method :lesson_of, :place_of, :class_of, :coach_first
  end
end
