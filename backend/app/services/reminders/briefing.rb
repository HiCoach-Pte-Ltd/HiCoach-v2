module Reminders
  # The coach's daily briefing (slice 8, piece 7; spec, "Notifications (Decided)" and "Slice 8's
  # choices"): at 8 pm, an alarm to each coach with a confirmed lesson or group class tomorrow, "Tomorrow:
  # 4 lessons, the first at 7:00 am"; none for a coach with nothing tomorrow. GET /api/v1/coach/briefing
  # gives the list (items) for the briefing screen. Phone app only: the push is all there is of it.
  #
  # A group class counts once it will run: open, and either past its 8 pm check for too few students, or made too
  # late for it (GroupClasses::MinimumCheck), or with enough students counted for it now, so a class that check is
  # about to cancel isn't announced. The line counts lessons and classes apart: "Tomorrow: 2 lessons and
  # 1 group class, the first at 7:00 am"; the first is whichever starts first.
  #
  # LapseRequestsJob runs it every minute; it does anything only from 8 pm to 10 pm. Each coach is
  # briefed once an evening: the reminders row (kind briefing, record_id the coach profile) keeps the
  # evening's 8 pm, and two runs at once send once (Reminder.claim). A briefing missed while the server
  # slept is made up at the next run before 10 pm, and not after. A coach who turned the briefing off
  # (coach_profiles.daily_briefing, PATCH /api/v1/me/notifications) gets none.
  class Briefing
    KIND = "briefing".freeze
    AT = 20
    UNTIL = 22
    ADDRESS = "/briefing".freeze

    # One lesson or class on the briefing.
    Item = Data.define(:kind, :record, :starts_at)

    # The coach's lessons and classes on date, earliest first.
    def self.items(coach_profile, date)
      day = date.in_time_zone...(date + 1).in_time_zone
      lessons = Lesson.where(coach_profile: coach_profile, status: "confirmed", starts_at: day).includes(:learner).to_a
      classes = GroupClass.where(coach_profile: coach_profile, status: "open", starts_at: day).includes(:sport).to_a
      counted = GroupClassPlace.counted.where(group_class_id: classes.map(&:id)).group(:group_class_id).count
      classes = classes.select { !_1.night_check_ahead? || counted.fetch(_1.id, 0) >= _1.min_students }
      (lessons.map { Item.new(kind: "lesson", record: _1, starts_at: _1.starts_at) } +
        classes.map { Item.new(kind: "group_class", record: _1, starts_at: _1.starts_at) }).sort_by { [ _1.starts_at, _1.kind ] }
    end

    # "Tomorrow: 4 lessons, the first at 7:00 am", "Tomorrow: 1 lesson, at 7:00 am", "Mon 14 Dec: 1 lesson and
    # 1 group class, the first at 9:00 am", "Tomorrow: nothing booked". The day is named from now.
    def self.line(items, date, now:)
      today = now.in_time_zone.to_date
      day = { today => "Today", today + 1 => "Tomorrow" }.fetch(date) { Copy.day(date) }
      return "#{day}: nothing booked" if items.empty?

      lessons, classes = items.partition { _1.kind == "lesson" }
      counts = [ (count(lessons.size, "lesson") if lessons.any?), (count(classes.size, "group class") if classes.any?) ].compact
      first = Copy.time(items.first.starts_at)
      "#{day}: #{counts.join(' and ')}, #{items.one? ? 'at' : 'the first at'} #{first}"
    end

    # "No place agreed yet.", for the one lesson that has none: "No place agreed yet for the 5:00 pm lesson.", or
    # "... for 2 lessons." nil when each has one. The briefing screen says it on the lesson's own row.
    def self.no_place(items)
      without = items.select { _1.kind == "lesson" && Places.line(_1.record).nil? }
      return if without.empty?
      return "#{Places::NONE_YET}." if items.one?

      "#{Places::NONE_YET} for #{without.one? ? "the #{Copy.time(without.first.starts_at)} lesson" : count(without.size, 'lesson')}."
    end

    # All the push says, which staff read before it goes (Admin::PhoneNotices).
    def self.body(items, date, now:) = [ line(items, date, now: now), no_place(items) ].compact.join(". ")

    # The briefing's push for date, or nil when nothing is booked then. It says "Tomorrow", so it is useful only
    # until midnight.
    def self.message(coach_profile, date, now:)
      items = items(coach_profile, date)
      return if items.empty?

      Push::Message.new(kind: KIND, title: "Daily briefing", body: body(items, date, now: now), address: "#{ADDRESS}?date=#{date.iso8601}",
                        alarm: true, channel: "reminders", expires_at: date.in_time_zone)
    end

    # The words once more when the push goes (ScheduledPushJob): for the day after the evening it was
    # claimed for, or nil when the coach has turned it off, nothing is booked any more, or the coach's
    # account is switched off (read from the database now).
    def self.again(user, coach_profile_id, now: Time.current)
      coach_profile = CoachProfile.find_by(id: coach_profile_id, user_id: user.id) or return
      row = Reminder.find_by(kind: KIND, record_id: coach_profile.id, user_id: user.id) or return
      return unless coach_profile.daily_briefing
      return if Identity::Access.refused_now?(user)

      message(coach_profile, row.reminded_at.in_time_zone.to_date + 1, now: now)
    end

    # The evening's 8 pm, while a briefing can go then (8 pm to 10 pm), else nil.
    def self.evening(now)
      at = now.in_time_zone
      at.change(hour: AT) if (AT...UNTIL).cover?(at.hour)
    end

    def self.count(number, noun) = "#{number} #{noun.pluralize(number)}"
    private_class_method :count, :no_place

    def initialize(now:)
      @now = now
    end

    # Sends the briefings due now; returns the ids of the coach profiles briefed. Read past the query
    # cache, as every job must.
    def call
      return [] if Import::V1::Quiet.on?

      ActiveRecord::Base.uncached { deliver(plan) }
    end

    # [coach profile, the evening this run read it was last briefed for] for each coach with something
    # tomorrow who hasn't had this evening's briefing. A switched-off coach gets none.
    def plan
      return [] unless (moment = Briefing.evening(@now))

      day = tomorrow.in_time_zone...(tomorrow + 1).in_time_zone
      ids = Lesson.where(status: "confirmed", starts_at: day).distinct.pluck(:coach_profile_id) |
            GroupClass.where(status: "open", starts_at: day).distinct.pluck(:coach_profile_id)
      return [] if ids.empty?

      sent = Reminder.where(kind: KIND, record_id: ids).to_h { [ _1.record_id, _1.reminded_at ] }
      CoachProfile.where(id: ids, daily_briefing: true).where.not(user_id: Identity::Access.shut.select(:id)).includes(:user)
                  .filter_map do |coach_profile|
        [ coach_profile, sent[coach_profile.id] ] unless sent[coach_profile.id] == moment
      end
    end

    # Writes the words first, so a coach whose classes all turn out not to count, or whose words fail,
    # isn't marked briefed; then claims and queues. Returns the ids of the coach profiles briefed.
    def deliver(plan)
      moment = Briefing.evening(@now)
      plan.filter_map do |coach_profile, read_at|
        next unless Briefing.message(coach_profile, tomorrow, now: @now)
        next unless Reminder.claim(kind: KIND, record_id: coach_profile.id, user_id: coach_profile.user_id, read_at: read_at,
                                   moment: moment, now: @now)

        Push.send_scheduled(coach_profile.user, KIND, coach_profile.id)
        coach_profile.id
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { not_briefed: "CoachProfile #{coach_profile.id}" })
        nil
      end
    end

    private

    def tomorrow = @now.in_time_zone.to_date + 1
  end
end
