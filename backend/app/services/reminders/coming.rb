module Reminders
  # The student's lesson reminder (slice 8, piece 7; spec, "Notifications (Decided)" and "Slice 8's
  # choices"): an ordinary notice a day before free cancelling ends, to everyone who can cancel the
  # lesson (the payer, and each parent of a child: Family), for lessons and group class places alike.
  # "Your lesson with Daniel is on Sat 19 Dec, 9:00 am. If you can't make it, cancel in the app by
  # Fri 18 Dec, 9:00 am."
  #
  # When free cancelling ends is the lesson's or class's own cancellation_window_closes_at, the rule the
  # lesson and cancel pages use. A place from the waiting list can also be given up free for an hour
  # after it is given (GroupClassPlace#free_until), which would put its reminder 23 hours before it was
  # booked: it gets none, as any booking after its moment.
  #
  # LapseRequestsJob runs it every minute, after the reminders for things waiting. Each lesson or place
  # is reminded once to each person, for its time: a reminders row (kind lesson_reminder or
  # class_reminder) keeps the moment it was reminded for, so a lesson moved to a new time is reminded
  # again for that time, if its moment is still ahead when it moves. Two runs at once send once
  # (Reminder.claim). A reminder missed while the server slept is made up at the next run, while free
  # cancelling hasn't ended, but never between 10 pm and 8 am: it waits for 8 am.
  class Coming
    # The push's kind, for a lesson and a class place alike.
    KIND = "lesson_reminder".freeze
    # The reminders rows' kinds: record_id is a Lesson, or a GroupClassPlace.
    LESSON = "lesson_reminder".freeze
    PLACE = "class_reminder".freeze
    BEFORE = 1.day
    # A moment between 10 pm and 8 am goes at 8 pm the evening before.
    EVENING = 20
    # The furthest ahead of a lesson its reminder can go: a day before the longest window closes,
    # brought forward to 8 pm by at most 12 hours. Only lessons starting this soon are read.
    LOOKAHEAD = CoachProfile::CANCELLATION_HOURS.max.hours + BEFORE + 12.hours
    # What a lesson or class counts as booked at its time from: its history (LessonEvent). A lesson or
    # place with no history (made before histories began, or brought over from v1) counts as booked
    # before its reminder.
    BOOKED_STEPS = %w[made accepted back_on moved].freeze

    # One reminder due now: the reminders row's kind, the Lesson or GroupClassPlace, who, the moment, and
    # the moment this run read the row at (nil: no row yet).
    Due = Data.define(:kind, :record, :user_id, :moment, :read_at)

    # The moment of the reminder about something whose free cancelling ends at closes_at: a day before,
    # or 8 pm the evening before when that falls between 10 pm and 8 am (the evening the night starts).
    def self.moment(closes_at)
      at = (closes_at - BEFORE).in_time_zone
      return at if Schedule::DAY_HOURS.cover?(at.hour)

      evening = at.hour >= Schedule::DAY_HOURS.last ? at.to_date : at.to_date - 1
      evening.in_time_zone.change(hour: EVENING)
    end

    # When the reminder goes, from now on: its moment, or now when that has passed (made up after a
    # sleeping server), or 8 am when now is in the night. nil when there is none: booked after its
    # moment (booked_at, nil for no history), or free cancelling ends first.
    def self.goes_at(closes_at, booked_at:, now:)
      at = moment(closes_at)
      return if booked_at && booked_at > at

      at = [ at, now ].max.in_time_zone
      at = (at.hour >= Schedule::DAY_HOURS.last ? at.tomorrow : at).change(hour: Schedule::DAY_HOURS.first) unless Schedule::DAY_HOURS.cover?(at.hour)
      at if at < closes_at
    end

    # The words of the reminder about record (a Lesson or a GroupClassPlace) to user.
    def self.message(record, user)
      if record.is_a?(GroupClassPlace)
        group_class = record.group_class
        whose = Emails.whose(record.learner, user)
        body = "#{group_class.shown_title} with #{coach_first(group_class)} is on #{Copy.day_time(group_class.starts_at)}. " \
               "If #{who(record.learner, user)} can't make it, cancel #{whose} place in the app by " \
               "#{Copy.day_time(group_class.cancellation_window_closes_at)}."
        Push::Message.new(kind: KIND, title: "Class reminder", body: body, address: "/my/classes/#{group_class.id}", alarm: false,
                          channel: "reminders")
      else
        body = "#{Emails.whose(record.learner, user).upcase_first} lesson with #{coach_first(record)} is on #{Copy.day_time(record.starts_at)}. " \
               "If #{who(record.learner, user)} can't make it, cancel in the app by #{Copy.day_time(record.cancellation_window_closes_at)}."
        Push::Message.new(kind: KIND, title: "Lesson reminder", body: body, address: "/my/lessons/#{record.id}", alarm: false,
                          channel: "reminders")
      end
    end

    # The words once more when the push goes (ScheduledPushJob), or nil when it shouldn't go any more:
    # the lesson or place was cancelled, isn't confirmed, was moved since (its moment isn't the one
    # reminded for), free cancelling has ended, or user can no longer cancel it.
    def self.again(user, kind, record_id, now: Time.current)
      row = Reminder.find_by(kind: kind, record_id: record_id, user_id: user.id) or return
      record = find(kind, record_id) or return
      closes_at = closes_at(record)
      return unless open?(record) && now < closes_at && moment(closes_at) == row.reminded_at && Family.member?(user, record)

      message(record, user)
    end

    def self.find(kind, record_id)
      kind == PLACE ? GroupClassPlace.includes(group_class: { coach_profile: :user }).find_by(id: record_id) : Lesson.find_by(id: record_id)
    end

    def self.open?(record)
      record.is_a?(GroupClassPlace) ? record.status == "confirmed" && record.group_class.status == "open" : record.status == "confirmed"
    end

    def self.closes_at(record) = (record.is_a?(GroupClassPlace) ? record.group_class : record).cancellation_window_closes_at

    # When a lesson or place counts as booked at its time from (BOOKED_STEPS; a place: when its student
    # last joined the class), or nil with no history. The run reads these for many at once.
    def self.booked_at(record)
      if record.is_a?(GroupClassPlace)
        LessonEvent.where(group_class_id: record.group_class_id, kind: "joined").where("data->>'learner' = ?", record.learner_id).maximum(:at)
      else
        LessonEvent.where(lesson_id: record.id, kind: BOOKED_STEPS).maximum(:at)
      end
    end

    # "you", or "Chloe" for a parent.
    def self.who(learner, user) = learner.name == user.name ? "you" : Copy.first_name(learner.name)
    def self.coach_first(record) = Copy.first_name(record.coach_profile.user.name)
    private_class_method :find, :who, :coach_first

    def initialize(now:)
      @now = now
    end

    # Sends what is due now; returns the Dues sent.
    def call
      return [] if Import::V1::Quiet.on?

      deliver(plan)
    end

    # What is due now and not yet sent for that moment.
    def plan
      # Only saves the reads at night: goes_at already holds every reminder until 8 am.
      return [] unless Schedule::DAY_HOURS.cover?(@now.in_time_zone.hour)

      found = lessons + places
      return [] if found.empty?

      sent = Reminder.where(kind: [ LESSON, PLACE ], record_id: found.map { _1[1] }).to_h { [ [ _1.kind, _1.record_id, _1.user_id ], _1.reminded_at ] }
      records = load(found)
      found.flat_map do |kind, record_id, moment, people|
        record = records[record_id] or next []
        people.filter_map do |user_id|
          read_at = sent[[ kind, record_id, user_id ]]
          Due.new(kind: kind, record: record, user_id: user_id, moment: moment, read_at: read_at) unless read_at == moment
        end
      end
    end

    # Writes the words, claims and queues each Due; returns those sent. A fault with one is logged by
    # id and error class, and doesn't use its reminder up.
    def deliver(plan)
      plan.select do |due|
        user = User.find(due.user_id)
        Coming.message(due.record, user)
        next false unless Reminder.claim(kind: due.kind, record_id: due.record.id, user_id: due.user_id, read_at: due.read_at,
                                         moment: due.moment, now: @now)

        Push.send_scheduled(user, due.kind, due.record.id)
        true
      rescue StandardError => e
        Rails.logger.error("Lesson reminder for user #{due.user_id} not sent: #{e.class}")
        false
      end
    end

    private

    # [kind, lesson id, moment, the people who can cancel it] for each confirmed lesson whose reminder
    # goes now.
    def lessons
      rows = Lesson.where(status: "confirmed", starts_at: @now...(@now + LOOKAHEAD))
                   .pluck(:id, :starts_at, :cancellation_window_hours, :cancellation_night_before_minute, :learner_id, :payer_id)
      rows = rows.select { |_, starts_at, hours, minute| due_soon?(closes(starts_at, hours, minute)) }
      return [] if rows.empty?

      booked = LessonEvent.where(lesson_id: rows.map(&:first), kind: BOOKED_STEPS).group(:lesson_id).maximum(:at)
      parents = parents_of(rows.map { _1[4] })
      rows.filter_map do |id, starts_at, hours, minute, learner_id, payer_id|
        closes_at = closes(starts_at, hours, minute)
        next unless Coming.goes_at(closes_at, booked_at: booked[id], now: @now) == @now

        [ LESSON, id, Coming.moment(closes_at), ([ payer_id ] + parents.fetch(learner_id, [])).compact.uniq ]
      end
    end

    # The same for each confirmed place in an open class. A place counts as booked when its student last
    # joined the class.
    def places
      rows = GroupClassPlace.confirmed.joins(:group_class).where(group_classes: { status: "open", starts_at: @now...(@now + LOOKAHEAD) })
                            .pluck(:id, "group_classes.id", "group_classes.starts_at", "group_classes.cancellation_window_hours",
                                   "group_classes.cancellation_night_before_minute", :learner_id, :payer_id)
      rows = rows.select { |_, _, starts_at, hours, minute| due_soon?(closes(starts_at, hours, minute)) }
      return [] if rows.empty?

      joined = LessonEvent.where(group_class_id: rows.map { _1[1] }.uniq, kind: "joined")
                          .group(:group_class_id, Arel.sql("data->>'learner'")).maximum(:at)
      parents = parents_of(rows.map { _1[5] })
      rows.filter_map do |id, class_id, starts_at, hours, minute, learner_id, payer_id|
        closes_at = closes(starts_at, hours, minute)
        next unless Coming.goes_at(closes_at, booked_at: joined[[ class_id, learner_id ]], now: @now) == @now

        [ PLACE, id, Coming.moment(closes_at), ([ payer_id ] + parents.fetch(learner_id, [])).compact.uniq ]
      end
    end

    # The rule of CancellationWindow, on the plucked columns.
    def closes(starts_at, hours, minute) = CancellationWindow.closes_at(starts_at, hours: hours, night_before_minute: minute)

    # Its moment has come and free cancelling hasn't ended: worth reading its history for.
    def due_soon?(closes_at) = Coming.moment(closes_at) <= @now && @now < closes_at

    # { learner id => the ids of its parents }, for the learners who are children (no login of their own).
    def parents_of(learner_ids)
      GuardianLink.joins(:learner).where(learner_id: learner_ids.uniq, learners: { user_id: nil }).pluck(:learner_id, :parent_id)
                  .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end

    # { record id => the Lesson or GroupClassPlace } for what is due.
    def load(found)
      ids = found.group_by(&:first).transform_values { |rows| rows.map { _1[1] } }
      lessons = Lesson.where(id: ids.fetch(LESSON, [])).includes(:learner, coach_profile: :user)
      places = GroupClassPlace.where(id: ids.fetch(PLACE, [])).includes(:learner, group_class: [ :sport, { coach_profile: :user } ])
      (lessons.to_a + places.to_a).index_by(&:id)
    end
  end
end
