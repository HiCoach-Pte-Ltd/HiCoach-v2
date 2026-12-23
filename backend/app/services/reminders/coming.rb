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
                          channel: "reminders", expires_at: group_class.starts_at)
      else
        body = "#{Emails.whose(record.learner, user).upcase_first} lesson with #{coach_first(record)} is on #{Copy.day_time(record.starts_at)}. " \
               "If #{who(record.learner, user)} can't make it, cancel in the app by #{Copy.day_time(record.free_to_cancel_until)}."
        Push::Message.new(kind: KIND, title: "Lesson reminder", body: body, address: "/my/lessons/#{record.id}", alarm: false,
                          channel: "reminders", expires_at: record.starts_at)
      end
    end

    # The words once more when the push goes (ScheduledPushJob), or nil when it shouldn't go any more:
    # the lesson or place was cancelled, isn't confirmed, was moved since (its moment isn't the one
    # reminded for), free cancelling has ended, or user can no longer cancel it. Nor does anything go
    # while user's account or the coach's is switched off, read from the database now, as a chat
    # message's push does (Push.deliver_chat): the lesson is being closed, and the coach is hidden.
    def self.again(user, kind, record_id, now: Time.current)
      row = Reminder.find_by(kind: kind, record_id: record_id, user_id: user.id) or return
      record = find(kind, record_id) or return
      closes_at = closes_at(record)
      return unless open?(record) && now < closes_at && moment(closes_at) == row.reminded_at && Family.member?(user, record)
      return if Identity::Access.refused_now?(user) || Identity::Access.refused_now?(coach_of(record).user)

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
    def self.coach_of(record) = (record.is_a?(GroupClassPlace) ? record.group_class : record).coach_profile
    private_class_method :find, :who, :coach_first, :coach_of

    def initialize(now:)
      @now = now
    end

    # Sends what is due now; returns the Dues sent. Read past the query cache, as every job must:
    # what another server wrote since this job's last read would otherwise be missed.
    def call
      return [] if Import::V1::Quiet.on?

      ActiveRecord::Base.uncached { deliver(plan) }
    end

    # What is due now and not yet sent for that moment. Something already reminded to everyone who can
    # cancel it is dropped as soon as its reminders rows are read, before its history or record is.
    def plan
      # Only saves the reads at night: goes_at already holds every reminder until 8 am.
      return [] unless Schedule::DAY_HOURS.cover?(@now.in_time_zone.hour)

      found = lessons + places
      return [] if found.empty?

      sent = Reminder.where(kind: [ LESSON, PLACE ], record_id: found.map(&:id)).to_h { [ [ _1.kind, _1.record_id, _1.user_id ], _1.reminded_at ] }
      found = found.reject { |due| due.people.all? { sent[[ due.kind, due.id, _1 ]] == due.moment } }
      found = in_time(found)
      return [] if found.empty?

      records = load(found)
      found.flat_map do |due|
        record = records[due.id] or next []
        due.people.filter_map do |user_id|
          read_at = sent[[ due.kind, due.id, user_id ]]
          Due.new(kind: due.kind, record: record, user_id: user_id, moment: due.moment, read_at: read_at) unless read_at == due.moment
        end
      end
    end

    # Writes the words, claims and queues each Due; returns those sent. A fault with one is reported by
    # the person's id, and doesn't use its reminder up.
    def deliver(plan)
      plan.select do |due|
        user = User.find(due.user_id)
        Coming.message(due.record, user)
        next false unless Reminder.claim(kind: due.kind, record_id: due.record.id, user_id: due.user_id, read_at: due.read_at,
                                         moment: due.moment, now: @now)

        Push.send_scheduled(user, due.kind, due.record.id)
        true
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { no_lesson_reminder: "User #{due.user_id}" })
        false
      end
    end

    private

    # A lesson or place whose reminder moment has come while free cancelling lasts: the reminders row's
    # kind, its id, when free cancelling ends, the moment, the people who can cancel it, and what its
    # history is looked up by (the lesson's id, or the class and the student's learner).
    Found = Data.define(:kind, :id, :closes_at, :moment, :people, :history)

    # Each confirmed lesson whose moment has come.
    def lessons
      # shortcut: scans every confirmed lesson in the next 4.5 days (LOOKAHEAD) each minute, and works out
      # its moment in Ruby; store each lesson's next reminder time in a column, indexed, once there are
      # tens of thousands of lessons in a 4.5-day span.
      rows = Lesson.where(status: "confirmed", starts_at: @now...(@now + LOOKAHEAD))
                   .pluck(:id, :starts_at, :cancellation_window_hours, :cancellation_night_before_minute, :learner_id, :payer_id)
      rows = rows.select { |_, starts_at, hours, minute| due_soon?(closes(starts_at, hours, minute)) }
      parents = parents_of(rows.map { _1[4] })
      rows.map do |id, starts_at, hours, minute, learner_id, payer_id|
        closes_at = closes(starts_at, hours, minute)
        Found.new(kind: LESSON, id: id, closes_at: closes_at, moment: Coming.moment(closes_at),
                  people: ([ payer_id ] + parents.fetch(learner_id, [])).compact.uniq, history: id)
      end
    end

    # The same for each confirmed place in an open class.
    def places
      rows = GroupClassPlace.confirmed.joins(:group_class).where(group_classes: { status: "open", starts_at: @now...(@now + LOOKAHEAD) })
                            .pluck(:id, "group_classes.id", "group_classes.starts_at", "group_classes.cancellation_window_hours",
                                   "group_classes.cancellation_night_before_minute", :learner_id, :payer_id)
      rows = rows.select { |_, _, starts_at, hours, minute| due_soon?(closes(starts_at, hours, minute)) }
      parents = parents_of(rows.map { _1[5] })
      rows.map do |id, class_id, starts_at, hours, minute, learner_id, payer_id|
        closes_at = closes(starts_at, hours, minute)
        Found.new(kind: PLACE, id: id, closes_at: closes_at, moment: Coming.moment(closes_at),
                  people: ([ payer_id ] + parents.fetch(learner_id, [])).compact.uniq, history: [ class_id, learner_id ])
      end
    end

    # Those booked in time (goes_at), from their history read for all at once: a lesson counts as booked
    # at its last BOOKED_STEPS step, a place when its student last joined the class.
    def in_time(found)
      lessons, places = found.partition { _1.kind == LESSON }
      booked = lessons.empty? ? {} : LessonEvent.where(lesson_id: lessons.map(&:history), kind: BOOKED_STEPS).group(:lesson_id).maximum(:at)
      unless places.empty?
        booked = booked.merge(LessonEvent.where(group_class_id: places.map { _1.history.first }.uniq, kind: "joined")
                                         .group(:group_class_id, Arel.sql("data->>'learner'")).maximum(:at))
      end
      found.select { Coming.goes_at(_1.closes_at, booked_at: booked[_1.history], now: @now) == @now }
    end

    # The rule of CancellationWindow, on the plucked columns.
    def closes(starts_at, hours, minute) = CancellationWindow.closes_at(starts_at, hours: hours, night_before_minute: minute)

    # Its moment has come and free cancelling hasn't ended: worth reading its reminders rows for.
    def due_soon?(closes_at) = Coming.moment(closes_at) <= @now && @now < closes_at

    # { learner id => the ids of its parents }, for the learners who are children (no login of their own).
    def parents_of(learner_ids)
      GuardianLink.joins(:learner).where(learner_id: learner_ids.uniq, learners: { user_id: nil }).pluck(:learner_id, :parent_id)
                  .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end

    # { record id => the Lesson or GroupClassPlace } for what is due.
    def load(found)
      ids = found.group_by(&:kind).transform_values { |rows| rows.map(&:id) }
      lessons = Lesson.where(id: ids.fetch(LESSON, [])).includes(:learner, coach_profile: :user)
      places = GroupClassPlace.where(id: ids.fetch(PLACE, [])).includes(:learner, group_class: [ :sport, { coach_profile: :user } ])
      (lessons.to_a + places.to_a).index_by(&:id)
    end
  end
end
