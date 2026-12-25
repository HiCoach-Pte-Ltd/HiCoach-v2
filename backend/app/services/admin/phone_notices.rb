module Admin
  # The words of the "Phone notices" section on a coach's and a student's page
  # (admin/shared/_phone_notices): the person's phones and their last pushes (PushMessage).
  module PhoneNotices
    SHOWN = 50

    OUTCOMES = {
      "sent" => "Sent",
      "recorded_only" => "Recorded only: this server has no Firebase project yet, so nothing was sent",
      "expired" => "Not sent: it was too late to be useful",
      "failed" => "Failed"
    }.freeze

    def self.platform(phone) = phone.platform == "ios" ? "iPhone" : "Android"

    def self.outcome(push) = OUTCOMES.fetch(push.outcome)

    # One thing waiting on the person's answer: what it is, when it was last reminded (nil: not yet)
    # and when its next reminder goes (nil: none before the lesson starts or it can't be answered).
    Waiting = Data.define(:label, :reminded_at, :next_at)

    # Everything waiting on the person's answer that gets reminders (Reminders::Waiting), the soonest
    # first. A coach's snooze holds the next reminder until it ends: what Reminders::Schedule gives at
    # that moment.
    def self.waiting(user, now:)
      # shortcut: reads everyone's waiting things and keeps this person's; give Reminders::Waiting a
      # filter by person if the admin page gets slow.
      things = Reminders::Waiting.new(now: now).things.select { _1.user_id == user.id }.sort_by { [ _1.soonest_at, _1.made_at ] }
      rows = Reminder.where(user: user, record_id: things.map(&:record_id)).index_by { [ _1.kind, _1.record_id, _1.user_id ] }
      read_students(things)
      snoozed_until = user.coach_profile&.requests_snoozed_until
      things.map do |thing|
        row = rows[thing.key]
        from = thing.coach? && snoozed_until && snoozed_until > now ? snoozed_until : now
        at = Reminders::Schedule.next_at(thing, last_at: row&.reminded_at, now: from)
        # updated_at: when the last push went; reminded_at is the moment of the schedule it was for.
        Waiting.new(label: Reminders::Words.label(thing, user).upcase_first, reminded_at: row&.updated_at, next_at: at)
      end
    end

    # Reads the student each thing is about (Reminders::Words.label) for all of them at once.
    def self.read_students(things)
      about = things.map { |thing| thing.record.try(:lesson) || thing.record.try(:group_class_place) || thing.record }
      ActiveRecord::Associations::Preloader.new(records: about.reject { _1.is_a?(LessonLink) }, associations: :learner).call
    end
    private_class_method :read_students

    # The next lesson reminder (Reminders::Coming) going to the person: when, and the lesson or class
    # it is about. nil when none is still to go.
    Coming = Data.define(:at, :label)
    # shortcut: reads the person's lessons and places of the next two weeks only, so a reminder for
    # something further off isn't shown; widen it if staff need that.
    COMING_AHEAD = 14.days

    def self.next_lesson_reminder(user, now:)
      soon = now...(now + COMING_AHEAD)
      lessons = Family.lessons(user).where(status: "confirmed", starts_at: soon).includes(:learner, coach_profile: :user)
      places = Family.places(user).confirmed.joins(:group_class).where(group_classes: { status: "open", starts_at: soon })
                     .includes(:learner, group_class: [ :sport, { coach_profile: :user } ])
      sent = Reminder.where(user: user, kind: [ Reminders::Coming::LESSON, Reminders::Coming::PLACE ]).to_h { [ _1.record_id, _1.reminded_at ] }
      booked = Reminders::Coming.booked_at(lesson_ids: lessons.map(&:id), class_ids: places.map(&:group_class_id).uniq)
      (lessons.to_a + places.to_a).filter_map do |record|
        closes_at = Reminders::Coming.closes_at(record)
        next if sent[record.id] == Reminders::Coming.moment(closes_at)

        history = record.is_a?(GroupClassPlace) ? [ record.group_class_id, record.learner_id ] : record.id
        at = Reminders::Coming.goes_at(closes_at, booked_at: booked[history], now: now)
        Coming.new(at: at, label: coming_label(record)) if at
      end.min_by(&:at)
    end

    # The coach's next daily briefing (Reminders::Briefing): tonight's, or tomorrow evening's once
    # tonight's has gone or it is past 10 pm. at: when it goes; says: its words, nil when nothing is
    # booked for the day after (date), so none goes; off: the coach turned it off.
    NextBriefing = Data.define(:at, :date, :says, :off)

    def self.next_briefing(coach_profile, now:)
      tonight = now.in_time_zone.change(hour: Reminders::Briefing::AT)
      sent = Reminder.find_by(kind: Reminders::Briefing::KIND, record_id: coach_profile.id)&.reminded_at
      evening = now.in_time_zone.hour >= Reminders::Briefing::UNTIL || sent == tonight ? tonight + 1.day : tonight
      date = evening.to_date + 1
      items = Reminders::Briefing.items(coach_profile, date)
      NextBriefing.new(at: [ evening, now ].max, date: date, says: (Reminders::Briefing.body(items, date, now: evening) if items.any?),
                       off: !coach_profile.daily_briefing)
    end

    # "Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am", "Beginners' clinic with Daniel on Tue 22 Dec, 9:00 am".
    def self.coming_label(record)
      if record.is_a?(GroupClassPlace)
        group_class = record.group_class
        "#{group_class.shown_title} with #{Copy.first_name(group_class.coach_profile.user.name)} on #{Copy.day_time(group_class.starts_at)}"
      else
        "#{record.learner.name}'s lesson with #{Copy.first_name(record.coach_profile.user.name)} on #{Copy.day_time(record.starts_at)}"
      end
    end
    private_class_method :coming_label
  end
end
