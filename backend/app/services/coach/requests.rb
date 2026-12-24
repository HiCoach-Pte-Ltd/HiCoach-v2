module Coach
  # The coach's Requests screen: everything waiting for an answer, oldest first.
  #   booking    a lesson waiting for the coach (not one that belongs to a series request)
  #   series     a repeating lesson waiting for the coach; it has no lesson yet, so its card is the first one
  #   reschedule a student asking to move a lesson that is booked
  # Students' weather reports (weather_reports), reports that the coach didn't show up
  # (no_show_reports), lessons whose card hold was lost close to them (lost_holds) and disagreements
  # about a lesson that wait for the coach's side (disagreements), and students who cancelled a group
  # class late (late_class_cancels), report that the coach didn't show up for it (class_no_show_reports), report the weather
  # in it (class_weather_reports) or disagree about their place in it (class_disagreements), are lists of their own, because an installed app from before them refuses
  # a request kind it doesn't know.
  class Requests
    # How many requests wait, all of those included; the Home and Schedule screens show this number.
    def self.waiting_count(coach)
      waiting_bookings(coach).count + waiting_series(coach).count + waiting_reschedules(coach).count +
        waiting_weather(coach).or(waiting_class_weather(coach)).count + waiting_no_shows(coach).or(waiting_class_no_shows(coach)).count + waiting_lost_holds(coach).count +
        waiting_disagreements(coach).count + waiting_late_class_cancels(coach).size
    end

    # The selections below are the only definition of "waiting": the list and the count both use them.
    # A waiting lesson that belongs to a waiting series is the series request, not a booking of its own.
    def self.waiting_bookings(coach)
      Lesson.where(coach_profile: coach).waiting_for_coach.where(
        "recurring_series_id IS NULL OR recurring_series_id NOT IN (SELECT id FROM recurring_series WHERE status = 'waiting_for_coach')"
      )
    end

    def self.waiting_series(coach)
      RecurringSeries.where(coach_profile: coach, status: "waiting_for_coach")
    end

    # Reschedule requests waiting for the coach: the ones the coach did not make.
    def self.waiting_reschedules(coach)
      waiting_reschedules_all_sides(coach).where.not(requested_by_id: coach.user_id)
    end

    # Students' weather reports the coach hasn't answered (spec, "Weather reports, coach no-show and
    # contests", 10 Dec 2026).
    def self.waiting_weather(coach)
      StudentWeatherReport.answerable.where(lessons: { coach_profile_id: coach.id })
    end

    # The same for a group class.
    def self.waiting_class_weather(coach)
      StudentWeatherReport.answerable.where(group_classes: { coach_profile_id: coach.id })
    end

    # Students' reports that the coach didn't show up, not answered yet (the same part of the spec).
    def self.waiting_no_shows(coach)
      NoShowReport.answerable.where(lessons: { coach_profile_id: coach.id })
    end

    # The same for a student's place in a group class.
    def self.waiting_class_no_shows(coach)
      NoShowReport.answerable.where(group_classes: { coach_profile_id: coach.id })
    end

    # Students' disagreements the coach hasn't answered and HiCoach hasn't decided (the same part of
    # the spec, 11 Dec 2026), about a lesson or a place in a class.
    def self.waiting_disagreements(coach)
      Disagreement.for_coach_to_answer.of_coach(coach)
    end

    # Lessons whose card hold was lost close to them, for the coach to teach or call off (spec, "A hold
    # lost close to the lesson", 11 Dec 2026).
    def self.waiting_lost_holds(coach)
      LostHold.answerable.where(lessons: { coach_profile_id: coach.id })
    end

    # Places in classes given up late, for the coach to say whether the student still counts (spec,
    # "Paying for a class", 11 Dec 2026).
    def self.waiting_late_class_cancels(coach, now: Time.current)
      ::GroupClasses::LateCancel.waiting_for(coach, now: now)
    end

    # Every waiting reschedule request on the coach's lessons, including the coach's own proposals
    # waiting for the student.
    def self.waiting_reschedules_all_sides(coach)
      RescheduleRequest.where(status: "waiting", lesson: Lesson.where(coach_profile: coach))
    end

    # id: what the request is answered by (the lesson, the series or the reschedule request).
    # occurrences: a series request's weeks (Series::Occurrences), or the weeks a series change would
    # give its series, limited to those it covers (Series::Occurrences.for_change); else nil.
    # change: what a series change changes ({scope, until_on, line}), else nil.
    # times: a reschedule request's or a booking's times when it offers several
    # (RescheduleRequest::OfferedTime), else nil. request: the RescheduleRequest, the booking's Lesson or
    # the RecurringSeries.
    Entry = Struct.new(:kind, :id, :made_at, :learner, :starts_at, :ends_at, :card, :note, :series, :occurrences, :change,
                       :times, :request, keyword_init: true)

    # How long snoozing hides the alarm-style pop-up (spec, "Notifications").
    SNOOZE = 30.minutes

    # Under a time that can't be picked any more (decided 7 Dec 2026).
    NO_LONGER_FREE = "No longer free".freeze
    # On a booking that isn't inside the coach's weekly hours: a custom time (spec, 11 Dec 2026).
    OUTSIDE_HOURS = "Outside your weekly hours".freeze

    def initialize(coach_profile)
      @coach = coach_profile
    end

    def call(now: Time.current)
      @now = now
      entries = (bookings + series_requests + reschedules).sort_by { [ _1.made_at, _1.starts_at, _1.card[:id] ] }
      @groups = same_time_groups(entries)
      @taught = taught(@groups.values.flatten.map(&:learner))
      { requests: entries.map { present(_1, entries) }, weather_reports: weather_reports, no_show_reports: no_show_reports,
        lost_holds: lost_holds, disagreements: disagreements, late_class_cancels: late_class_cancels,
        class_no_show_reports: class_no_show_reports, class_weather_reports: class_weather_reports, class_disagreements: class_disagreements }
    end

    private

    def weather_reports
      reports(self.class.waiting_weather(@coach).includes(:reported_by)) do |report, payment|
        payer = payment.payer_first_name
        [ report.answer_by, LessonDetailLines.student_weather(report, payer: payer, now: @now), LessonDetailLines.student_weather_answer_by(report) ]
      end
    end

    def no_show_reports
      reports(self.class.waiting_no_shows(@coach).includes(:reported_by)) do |report, payment|
        payer = payment.payer_first_name
        [ report.answer_by, LessonDetailLines.no_show(report, payer: payer), LessonDetailLines.no_show_answer_by(report) ]
      end
    end

    # Oldest first, about lessons and about places in classes: read once for both lists.
    def all_disagreements
      @all_disagreements ||= self.class.waiting_disagreements(@coach)
                                 .preload(:opened_by, lesson: [ :learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests ],
                                                      group_class_place: [ :learner, :group_class ])
                                 .sort_by { [ _1.opened_at, _1.id ] }
    end

    # line says whose; text is what they wrote.
    def disagreements
      all_disagreements.select(&:lesson_id).map do |disagreement|
        lesson = disagreement.lesson
        { id: disagreement.id, lesson: LessonCard.call(lesson, now: @now), learner_photo_url: lesson.learner.photo_url,
          line: "#{Copy.first_name(disagreement.opened_by.name)} disagrees about this lesson. Send your side, then HiCoach decides.",
          text: disagreement.reason }
      end
    end

    # The soonest class first. id is the place's: it answers the question, with the class's id.
    def late_class_cancels
      self.class.waiting_late_class_cancels(@coach, now: @now).map do |place|
        ::GroupClasses::LateCancel.about(place, asked: true, now: @now).merge(group_class: class_ref(place.group_class), learner_photo_url: place.learner.photo_url)
      end
    end

    # The soonest to run out unanswered first. id is the place's: it answers the report, with the class's id.
    def class_no_show_reports
      found = self.class.waiting_class_no_shows(@coach).includes(:reported_by, group_class_place: [ :learner, :payer, { group_class: :shown_places } ])
      found.sort_by { [ _1.answer_by, _1.id ] }.map do |report|
        words = ::GroupClasses::NoShowWords.new(report)
        learner = report.learner
        { id: report.group_class_place_id, group_class: class_ref(report.occasion), learner_name: learner.name, learner_photo_url: learner.photo_url,
          line: words.coach_line, answer_by: LessonCard.iso(report.answer_by), answer_by_line: words.answer_by_line }
      end
    end

    # The same about a student's place in a class. id is the place's: it is answered with the class's id.
    def class_disagreements
      all_disagreements.select(&:group_class_place_id).map do |disagreement|
        learner = disagreement.learner
        whose = "#{Copy.first_name(learner.name)}'s place in " unless learner.user_id == disagreement.opened_by_id
        { id: disagreement.group_class_place_id, group_class: class_ref(disagreement.occasion), learner_name: learner.name, learner_photo_url: learner.photo_url,
          line: "#{Copy.first_name(disagreement.opened_by.name)} disagrees about #{whose}this class. " \
                "Send your side, then HiCoach decides.",
          text: disagreement.reason }
      end
    end

    # The same for weather. The answer is for the whole class.
    def class_weather_reports
      found = self.class.waiting_class_weather(@coach).includes(:reported_by, group_class_place: [ :learner, :group_class ])
      found.sort_by { [ _1.answer_by, _1.id ] }.map do |report|
        words = ::GroupClasses::StudentWeatherWords.new(report, now: @now)
        learner = report.learner
        { id: report.group_class_place_id, group_class: class_ref(report.occasion), learner_name: learner.name, learner_photo_url: learner.photo_url,
          line: words.coach_line, answer_by: LessonCard.iso(report.answer_by), answer_by_line: words.answer_by_line }
      end
    end

    def class_ref(group_class)
      { id: group_class.id, title: group_class.shown_title, starts_at: LessonCard.iso(group_class.starts_at),
        ends_at: LessonCard.iso(group_class.ends_at), location_name: group_class.location_name }
    end

    def lost_holds
      reports(self.class.waiting_lost_holds(@coach)) do |record, payment|
        [ record.lesson.starts_at, LessonDetailLines.lost_hold(payment), LessonDetailLines.lost_hold_answer_by(record.lesson) ]
      end
    end

    # The soonest to run out unanswered first. id is the report's; the lesson's id answers it.
    # The block gives until when a report can be answered and its two sentences.
    def reports(waiting)
      found = waiting.includes(lesson: [ :learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests ])
      found.map do |report|
        lesson = report.lesson
        answer_by, line, answer_by_line = yield(report, Lessons::Payment.new(lesson, now: @now))
        { id: report.id, lesson: LessonCard.call(lesson, now: @now), learner_photo_url: lesson.learner.photo_url,
          line: line, answer_by: LessonCard.iso(answer_by), answer_by_line: answer_by_line }
      end.sort_by { _1.values_at(:answer_by, :id) }
    end

    def bookings
      found = self.class.waiting_bookings(@coach)
                  .includes(:learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests, :booking_times)
      credit = LessonCredit.for(found, now: @now)
      found.map do |lesson|
        Entry.new(kind: "booking", id: lesson.id, made_at: lesson.created_at, learner: lesson.learner,
                  starts_at: lesson.starts_at, ends_at: lesson.ends_at,
                  card: LessonCard.call(lesson, money: true, credit: credit[lesson.id], now: @now),
                  note: lesson.student_note_for_coach, series: nil,
                  times: (lesson.times if lesson.several_times?), request: lesson)
      end
    end

    def series_requests
      self.class.waiting_series(@coach).includes(:learner, :payer, :promo_code, :series_periods, :series_weeks).map do |series|
        card = LessonCard.for_series(series, now: @now)
        Entry.new(kind: "series", id: series.id, made_at: series.created_at, learner: series.learner,
                  starts_at: series.first_starts_at, ends_at: series.first_starts_at + series.duration_minutes.minutes,
                  card: card, note: series.student_note_for_coach, series: card[:series], request: series,
                  occurrences: Series::Occurrences.new(series))
      end
    end

    def reschedules
      found = self.class.waiting_reschedules(@coach)
                  .includes(:requested_by, :reschedule_request_times, :reschedule_request_weeks,
                            lesson: [ :learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests ])
      credit = LessonCredit.for(found.map(&:lesson), now: @now)
      found.map do |request|
        lesson = request.lesson
        series_change = request.scope != "this_lesson"
        Entry.new(kind: "reschedule", id: request.id, made_at: request.created_at, learner: lesson.learner,
                  starts_at: request.new_starts_at, ends_at: request.new_ends_at,
                  card: LessonCard.call(lesson, money: true, credit: credit[lesson.id], now: @now),
                  note: request.student_note_for_coach, series: nil,
                  occurrences: (Series::Occurrences.for_change(request) if series_change),
                  change: (change(request) if series_change),
                  times: (request.times if request.several_times?), request: request)
      end
    end

    # A student's series change: its scope, until date and the line saying what it changes (the
    # Reschedule screen's: "From Sat 19 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am."
    # or "From Sun 20 Dec, every Sun at 9:00 am."), then the weeks it skips ("Skipped: Sat 2 Jan.").
    def change(request)
      lesson = request.lesson
      line =
        if request.scope == "all_later" then RescheduleLines.all_later(request.new_starts_at)
        else RescheduleLines.period(lesson, request.until_on)
        end
      skipped = LessonDetailLines.skipped(request)
      { scope: request.scope, until_on: request.until_on&.iso8601, line: [ line, skipped ].compact.join(" ") }
    end

    def present(entry, all)
      { kind: entry.kind, id: entry.id, lesson: entry.card, learner_photo_url: entry.learner.photo_url,
        student_note: entry.note.presence, asked_by: asked_by(entry), series: entry.series, change: entry.change, times: times(entry),
        make_up_line: make_up_line(entry), class_lines: class_lines(entry), also_requested_by: also_requested_by(entry, all),
        outside_hours_line: time_line(entry), sport_line: sport_line(entry), place_line: place_line(entry), same_time: same_time(entry) }
    end

    # Which sport is asked for, for a coach who teaches more than one; nil for a request to move a lesson.
    def sport_line(entry)
      return if entry.kind == "reschedule"

      @several_sports = @coach.coach_sports.many? if @several_sports.nil?
      entry.request.sport.name if @several_sports
    end

    # Beside the place: "No place agreed yet. You book the court". nil for a request to move a lesson, and when the
    # place is there and the student didn't say who books the court.
    def place_line(entry)
      return if entry.kind == "reschedule"

      asked = entry.request
      court = case asked.court_booker
      when "coach" then "You book the court"
      when "student" then "#{Copy.first_name(asked.payer.name).upcase_first} books the court"
      end
      [ ("No place agreed yet" unless asked.location_name), court ].compact.join(". ").presence
    end

    # What the coach should know about the time before they accept, none of which stops it: "Outside your weekly hours. Your
    # Google Calendar is busy then." or what they have on themselves (OwnPlans). nil when there is nothing. The app shows
    # outside_hours_line as it is sent.
    def time_line(entry)
      said = [ own_plans.line(times_asked(entry)), busy_line(entry) ].compact.join(" ").presence
      [ outside_hours_line(entry), said ].compact.join(". ").presence
    end

    def own_plans = @own_plans ||= OwnPlans.new(@coach, now: @now)

    # For a weekly request or change, the weeks New lesson checks.
    def times_asked(entry) = entry.occurrences ? weeks_ahead(entry) : wanted(entry)

    # Which of the times asked for the coach's own calendar is busy at now, as it was last read: an event added
    # after the request.
    def busy_line(entry)
      times = times_asked(entry)
      busy = times.select { |time| busy_blocks.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, time.starts_at, time.ends_at) } }
      return if busy.empty?

      google = CalendarConnection.all_google?([ @coach.user ])
      return Copy.calendar_busy(google: google) if times.one?

      Copy.calendar_busy(google: google, at: busy.map { entry.occurrences ? Copy.day(_1.starts_at) : Copy.day_time(_1.starts_at) })
    end

    def busy_blocks = @busy_blocks ||= @coach.user.calendar_busy_blocks.where("ends_at > ?", @now).to_a

    def weeks_ahead(entry)
      entry.occurrences.between(entry.starts_at, entry.starts_at + LessonLinks::Check::WEEKS_CHECKED.weeks).reject { _1.status == "skipped" }
    end

    # Who asked to move the lesson, by first name: either parent of a child can. nil for any other request.
    def asked_by(entry) = (Copy.first_name(entry.request.requested_by.name) if entry.kind == "reschedule")

    # OUTSIDE_HOURS for a booking whose time isn't inside one block of the coach's hours on that
    # date as they are now; nil for any other request.
    def outside_hours_line(entry)
      return unless entry.kind == "booking"

      OUTSIDE_HOURS if ::Requests::CustomTime.outside_hours?(@coach, entry.starts_at, entry.ends_at)
    end

    # For a request that competes with others, what the app needs to show them as one stack of cards
    # (spec, "Booking a lesson", Joshua, 11 Dec 2026); nil for any other request.
    #   id            the stack's, the same for every request in it: the oldest one's id
    #   history_line  "New student", or "14 lessons with you since Mar 2026"
    #   compare_line  how it differs from the highest-earning other request in the stack, or nil
    #   confirm       whether accepting it asks the coach first (CoachProfile#confirm_same_time_accept)
    def same_time(entry)
      members = @groups[entry] or return
      { id: members.first.id, history_line: history_line(entry.learner), compare_line: compare_line(entry, members),
        confirm: @coach.confirm_same_time_accept }
    end

    # Requests that compete, directly or through another, are one stack: entry => its stack, oldest
    # first. A request that competes with none is left out.
    def same_time_groups(entries)
      stack = entries.each_index.to_a
      root = ->(i) { stack[i] == i ? i : (stack[i] = root.(stack[i])) }
      entries.each_index.to_a.combination(2).each do |i, j|
        a, b = entries.values_at(i, j)
        stack[root.(j)] = root.(i) if a.learner != b.learner && compete?(a, b)
      end
      entries.each_index.group_by { root.(_1) }.values.select { _1.size > 1 }
             .flat_map { |indexes| members = entries.values_at(*indexes); members.map { [ _1, members ] } }.to_h
    end

    # learner id => [lessons taught, the first one's start], for these learners with this coach.
    def taught(learners)
      return {} if learners.empty?

      Lesson.completed.where(coach_profile: @coach, learner_id: learners.map(&:id))
            .group(:learner_id).pluck(:learner_id, Arel.sql("COUNT(*)"), Arel.sql("MIN(starts_at)"))
            .to_h { |id, count, first| [ id, [ count, first ] ] }
    end

    def history_line(learner)
      count, first = @taught[learner.id]
      return "New student" unless count

      "#{count} #{count == 1 ? 'lesson' : 'lessons'} with you since #{first.in_time_zone.strftime('%b %Y')}"
    end

    # Against the other request that earns the most: what the coach earns, when a card alone pays for
    # both ("S$7.72 more than Priya"); else how each pays, when one uses credit alone and the other a
    # card alone. Earnings are compared only between card-paid lessons, because what a credit lesson earns
    # isn't on the card (LessonMoney). nil when neither can be said, such as for a series request
    # or one that credit pays for in part.
    def compare_line(entry, members)
      other = (members - [ entry ]).max_by { earns(_1) || -1 }
      name = Copy.first_name(other.learner.name)
      mine, theirs = earns(entry), earns(other)
      return if both?(entry) || both?(other)

      if mine && theirs
        difference = mine - theirs
        return "Earns the same as #{name}" if difference.zero?

        "#{Copy.money(difference.abs)} #{difference.positive? ? 'more' : 'less'} than #{name}"
      elsif credit?(entry) && theirs
        "Paid with credit; #{name} pays by card"
      elsif credit?(other) && mine
        "Pays by card; #{name} pays with credit"
      end
    end

    # nil for a weekly request, which isn't compared (spec, "Booking a lesson").
    def earns(entry) = (entry.card.dig(:money, :coach_receives_cents) unless entry.kind == "series")

    def credit?(entry) = entry.card[:credit].present?

    # Paid partly with credit and partly by card: its own card says both parts (LessonCredit).
    def both?(entry) = credit?(entry) && !earns(entry).nil?

    # For a booking in place of a skipped week, as on the lesson's page; nil for any other request.
    def make_up_line(entry) = (LessonDetailLines.make_up(entry.request) if entry.kind == "booking")

    # For a booking or a weekly request that asks for a group class: its size, what each student pays and
    # what the coach earns (GroupClasses::AskedFor); empty for any other request.
    def class_lines(entry)
      entry.kind != "reschedule" && entry.request.for_class? ? ::GroupClasses::AskedFor.coach_lines(entry.request) : []
    end

    # The times a reschedule request, or a booking, offers when there are several, earliest first, each
    # with whether it can still be picked; nil for any other request.
    def times(entry)
      return unless entry.times

      entry.times.map do |time|
        free = if entry.kind == "booking" then ::Requests::AcceptBooking.free?(entry.request, time, now: @now)
        else Reschedules::Answer.free?(entry.request, time, entry.request.lesson, now: @now)
        end
        { starts_at: LessonCard.iso(time.starts_at), ends_at: LessonCard.iso(time.ends_at), label: Copy.day_time(time.starts_at),
          free: free, line: (NO_LONGER_FREE unless free) }
      end
    end

    # The other learners with a request waiting for a time that overlaps this one by at least a minute.
    # A series request competes in every week, not only its first (accepting either declines the other);
    # so does a series change, week by week, with series requests (Requests::DeclineCompeting).
    def also_requested_by(entry, all)
      all.select { _1 != entry && _1.learner != entry.learner && compete?(_1, entry) }.map { _1.learner.name }.uniq
    end

    # Two series requests, or a series request and a series change, compete when any of their weeks
    # meet (Series::Clash), from the earlier first week. A series change and a one-off request compete
    # at the change's first new time only.
    def compete?(a, b)
      if a.occurrences && b.occurrences
        return Series::Clash.first_shared_week(a.occurrences, b.occurrences, from: [ a.starts_at, b.starts_at ].min).present?
      end
      return any_time_overlaps?(a, b) if !(a.occurrences || b.occurrences) || a.change || b.change

      week_at?(a, b) || week_at?(b, a)
    end

    # Whether any time a wants overlaps any time b wants (a reschedule offering several wants each).
    def any_time_overlaps?(a, b)
      wanted(a).any? { |x| wanted(b).any? { |y| Overlap.overlaps?(x.starts_at, x.ends_at, y.starts_at, y.ends_at) } }
    end

    def wanted(entry) = entry.times || [ RescheduleRequest::OfferedTime.new(entry.starts_at, entry.ends_at) ]

    # Whether series request a has a week overlapping b's time.
    def week_at?(a, b)
      a.occurrences.present? && Series::Clash.week_at(a.occurrences, b.starts_at, b.ends_at).present?
    end
  end
end
