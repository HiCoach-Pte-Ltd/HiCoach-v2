# The design's sample world as development data: Daniel Reyes, a Singapore tennis coach, his students,
# the sample week (Mon 7 - Sun 13 Dec 2026), four requests waiting, a holiday (with the series weeks
# it skips), a busy block, calendar connections, earnings and a withdrawal. The same world is in test/fixtures; this is a separate copy so the app can be
# run and shown. Nothing is loaded from the fixture files at runtime.
#
#   SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 12))   # the dates exactly as designed
#   SampleWorld.load!(anchor_saturday: Date.new(2027, 3, 6))     # every date moved by whole weeks
#
# Weekdays and Singapore clock times never change; only the week does. Running it again replaces the
# sample data instead of adding to it.
module SampleWorld
  ZONE = ActiveSupport::TimeZone["Asia/Singapore"]
  DESIGN_SATURDAY = Date.new(2026, 12, 12)
  COACH_EMAIL = "daniel@example.sg"

  # name, email, roles. Only the coach can sign in (and only when a password is given).
  PEOPLE = {
    daniel: [ "Daniel Reyes", COACH_EMAIL, %w[coach] ],
    priya: [ "Priya Lim", "priya@example.sg", %w[student] ],
    alex: [ "Alex Tan", "alex@example.sg", %w[student] ],
    james_wong: [ "James Wong", "james.wong@example.sg", %w[student] ],
    lisa: [ "Lisa Moh", "lisa.moh@example.sg", %w[student parent] ],
    marcus: [ "Marcus Tan", "marcus.tan@example.sg", %w[student] ],
    james_wu: [ "James Wu", "james.wu@example.sg", %w[student] ],
    sarah_koh: [ "Sarah Koh", "sarah.koh@example.sg", %w[student] ],
    ravi_nair: [ "Ravi Nair", "ravi.nair@example.sg", %w[student] ],
    sarah_chen: [ "Sarah Chen", "sarah.chen@example.sg", %w[student] ]
  }.freeze
  EMAILS = PEOPLE.values.map { _1[1] }.freeze

  # Daniel's weekly hours: weekday (1 = Monday ... 7 = Sunday) => [from hour, to hour] spans.
  WEEKLY_HOURS = {
    1 => [ [ 7, 10 ], [ 17, 21 ] ],
    2 => [ [ 17, 21 ] ],
    3 => [ [ 7, 10 ], [ 17, 21 ] ],
    4 => [ [ 17, 21 ] ],
    5 => [],
    6 => [ [ 7, 12 ], [ 16, 19 ] ],
    7 => [ [ 7, 11 ] ]
  }.freeze

  HOURLY_RATE_CENTS = 8000
  # The package Daniel offers: 10 hours of tennis for S$750, paid as each hour is used.
  PACKAGE = { hours: 10, price_cents: 75_000 }.freeze
  WINDOW_HOURS = 24
  # Chloe's and Ravi Nair's series lessons are paid with credits (1 credit each); everyone else pays by card.
  CREDIT_SERIES = %i[chloe_saturdays ravi_mondays].freeze
  CREDIT_MINUTES = 60
  CREDIT_BOUGHT_AT = "2026-11-28 10:00"

  # What to search Google Maps for to place each sample place on the map. The two tennis centres are
  # real places; a condo court is placed at its area, so its forecast is for the right part of
  # Singapore. The words shown stay as they are.
  PLACE_SEARCHES = {
    "Kallang Tennis Centre" => "Kallang Tennis Centre",
    "Farrer Park Tennis Centre" => "Farrer Park Tennis Centre",
    "Condo court, East Coast" => "East Coast Park",
    "Condo court, Novena" => "Novena",
    "Condo court, Bukit Timah" => "Bukit Timah",
    "Condo court, Tiong Bahru" => "Tiong Bahru"
  }.freeze

  def self.load!(anchor_saturday:, coach_password: nil)
    raise "The sample world is development data and must never be loaded in production." unless allowed_here?

    anchor = anchor_saturday.to_date
    raise ArgumentError, "anchor_saturday must be a Saturday, got #{anchor.iso8601}" unless anchor.saturday?

    ActiveRecord::Base.transaction do
      clear!
      Loader.new(weeks: (anchor - DESIGN_SATURDAY).to_i / 7, coach_password: coach_password).run
    end
    # Outside the transaction: it asks Google.
    link_places!
  end

  # Gives the sample coach's lessons and weekly lessons the Google Maps place their words name, so
  # the chance of rain and the rain check show on them as on a lesson made today (spec, "Weather on
  # the lesson card": only a place picked from Google Maps has a map position). Only while place
  # search works; a place Google doesn't find stays typed. Charges already set are left as they are.
  # Running it again links only what isn't linked yet. Returns how many places were linked.
  def self.link_places!(now: Time.current)
    return 0 unless Places.working?

    coach = CoachProfile.joins(:user).find_by(users: { email: COACH_EMAIL })
    return 0 unless coach

    PLACE_SEARCHES.count do |words, search|
      unlinked = [ Lesson, RecurringSeries ].map { _1.where(coach_profile: coach, location_name: words, place_id: nil) }
      next false unless unlinked.any?(&:exists?)

      suggestion = Places.suggest(search).first
      next false unless suggestion

      place = Places.pick(suggestion.google_place_id, now: now)
      unlinked.each { _1.update_all(place_id: place.id, updated_at: now) }
      true
    rescue Places::Unavailable, Places::NotFound
      false
    end
  end

  # Never on the live server. The test server (staging) runs in production mode with HICOACH_STAGING=1 and
  # holds only made-up people, so the sample week may go there.
  def self.allowed_here?
    !Rails.env.production? || ENV["HICOACH_STAGING"] == "1"
  end

  # Removes the sample coach's world and the sample people, so loading twice never doubles anything.
  def self.clear!
    users = User.where(email: EMAILS)
    coach = CoachProfile.where(user: users.where(email: COACH_EMAIL))
    series = RecurringSeries.where(coach_profile: coach).or(RecurringSeries.where(payer: users))
    lessons = Lesson.where(coach_profile: coach).or(Lesson.where(payer: users)).or(Lesson.where(recurring_series: series))
    learner_ids = (Learner.where(user: users).ids + lessons.pluck(:learner_id) + series.pluck(:learner_id)).uniq

    student_holidays = StudentHoliday.where(learner_id: learner_ids).or(StudentHoliday.where(coach_profile: coach)).or(StudentHoliday.where(set_by: users))
    coach_holidays = CoachHoliday.where(coach_profile: coach)
    # Chats with the sample coach or the sample people, and anything they wrote.
    conversations = Conversation.where(coach_profile: coach).or(Conversation.where(person: users))
    ChatReport.where(conversation: conversations).or(ChatReport.where(reporter: users)).delete_all
    Message.where(conversation: conversations).or(Message.where(sender: users)).delete_all
    conversations.delete_all
    # What the coach journeys record about sample lessons, series, holidays and people.
    PenaltyPoint.where(coach_profile: coach).or(PenaltyPoint.where(lesson: lessons)).delete_all
    coach.update_all(requests_snoozed_until: nil)
    WeatherReport.where(lesson: lessons).or(WeatherReport.where(reported_by: users)).or(WeatherReport.where(waived_by: users)).delete_all
    CreditRefund.where(lesson: lessons).or(CreditRefund.where(waived_by: users)).delete_all
    Notification.where(user: users).or(Notification.where(lesson: lessons)).or(Notification.where(recurring_series: series))
                .or(Notification.where(coach_holiday: coach_holidays)).delete_all
    SeriesWeek.where(recurring_series: series).or(SeriesWeek.where(lesson: lessons)).or(SeriesWeek.where(coach_holiday: coach_holidays)).delete_all
    requests = RescheduleRequest.where(lesson: lessons).or(RescheduleRequest.where(requested_by: users)).or(RescheduleRequest.where(answered_by: users))
    SeriesPeriod.where(recurring_series: series).or(SeriesPeriod.where(reschedule_request: requests)).delete_all
    RescheduleRequestWeek.where(reschedule_request: requests).delete_all
    # Cancellations and reschedule requests on sample lessons, made by sample people, or pointing at sample holidays.
    Cancellation.where(lesson: lessons).or(Cancellation.where(cancelled_by: users)).or(Cancellation.where(waived_by: users))
                .or(Cancellation.where(student_holiday: student_holidays)).or(Cancellation.where(coach_holiday: coach_holidays)).delete_all
    requests.delete_all
    student_holidays.delete_all
    credit = CreditBatch.where(coach_profile: coach).or(CreditBatch.where(payer: users)).or(CreditBatch.where(lesson: lessons))
    CreditUse.where(credit_batch: credit).or(CreditUse.where(lesson: lessons)).delete_all
    credit.delete_all
    purchases = PackagePurchase.where(coach_profile: coach).or(PackagePurchase.where(payer: users))
    CoachEarning.where(coach_profile: coach).or(CoachEarning.where(lesson: lessons)).or(CoachEarning.where(package_purchase: purchases)).delete_all
    purchases.delete_all
    PackageLink.where(coach_profile: coach).or(PackageLink.where(payer: users)).or(PackageLink.where(claimed_by: users))
               .or(PackageLink.where(learner_id: learner_ids)).delete_all
    Withdrawal.where(coach_profile: coach).delete_all
    LessonEvent.where(lesson: lessons).or(LessonEvent.where(user: users)).delete_all
    lessons.delete_all
    series.delete_all
    Learner.where(id: learner_ids).destroy_all
    users.destroy_all
  end

  # Writes one copy of the world with every date moved forward by `weeks` whole weeks.
  class Loader
    def initialize(weeks:, coach_password:)
      @days = weeks * 7
      @coach_password = coach_password
    end

    def run
      create_people
      create_coach
      create_series
      create_lessons
      create_requests_and_cancellations
      create_credit
      create_money
      create_chats
    end

    private

    # "2026-12-12 09:00" as Singapore time, moved by the weeks.
    def at(text) = ZONE.parse(text) + @days.days
    def on(text) = Date.iso8601(text) + @days

    def create_people
      @users = PEOPLE.to_h do |key, (name, email, roles)|
        user = User.new(name: name, email: email, roles: roles)
        user.password = @coach_password if key == :daniel && @coach_password.present?
        user.save!
        [ key, user ]
      end
      @learners = {
        priya: learner("Priya Lim", :priya), alex: learner("Alex Tan", :alex),
        james_wong: learner("James Wong", :james_wong), marcus: learner("Marcus Tan", :marcus),
        # Lisa Moh's daughter: no login of her own, Lisa pays. Born in 2017: "9 this year" in 2026.
        chloe: Learner.create!(name: "Chloe", birth_year: 2017),
        # A sample picture address so the Requests screen has a photo to show; not a real file.
        james_wu: Learner.create!(name: "James Wu", user: @users[:james_wu], photo_url: "https://hicoach.app/images/learners/james-wu.jpg"),
        sarah_koh: learner("Sarah Koh", :sarah_koh), ravi_nair: learner("Ravi Nair", :ravi_nair),
        sarah_chen: learner("Sarah Chen", :sarah_chen)
      }
      @payers = @users.merge(chloe: @users[:lisa])
    end

    def learner(name, user_key) = Learner.create!(name: name, user: @users[user_key])

    def create_coach
      @coach = CoachProfile.create!(user: @users[:daniel], slug: "daniel-reyes",
                                    photo_url: "https://hicoach.app/images/coaches/daniel-reyes.jpg")
      @tennis = Sport.find_by("lower(name) = ?", "tennis") || Sport.create!(name: "Tennis")
      CoachSport.create!(coach_profile: @coach, sport: @tennis, hourly_rate_cents: HOURLY_RATE_CENTS)
      Package.create!(coach_profile: @coach, sport: @tennis, **PACKAGE)
      WEEKLY_HOURS.each do |weekday, spans|
        spans.each do |from, to|
          WeeklyAvailability.create!(coach_profile: @coach, weekday: weekday, start_minute: from * 60, end_minute: to * 60)
        end
      end
      CalendarConnection.create!(user: @users[:daniel], google_account: "daniel.reyes@gmail.example")
      # The students the design draws with Google Calendar connected.
      { priya: "priya.lim", lisa: "lisa.moh", sarah_chen: "sarah.chen", ravi_nair: "ravi.nair" }.each do |key, account|
        CalendarConnection.create!(user: @users[key], google_account: "#{account}@gmail.example")
      end
      # Daniel's Google Calendar: busy Tue 15 Dec 7:00 - 9:00 pm.
      CalendarBusyBlock.create!(user: @users[:daniel], starts_at: at("2026-12-15 19:00"), ends_at: at("2026-12-15 21:00"))
      @holiday = CoachHoliday.create!(coach_profile: @coach, starts_on: on("2026-12-24"), ends_on: on("2026-12-27"),
                                      set_at: at("2026-12-01 09:00"))
    end

    # An active series' lessons are created up to its last lesson below (lessons_created_until).
    def create_series
      @series = {
        chloe_saturdays: series(:chloe, weekday: 6, minute: 11 * 60, starts_on: "2026-11-07", place: "Condo court, East Coast", status: "active",
                                        created_until: "2027-01-02"),
        ravi_mondays: series(:ravi_nair, weekday: 1, minute: 19 * 60, starts_on: "2026-12-14", place: "Condo court, Novena", status: "active",
                                         created_until: "2026-12-28"),
        sarah_chen_thursdays: series(:sarah_chen, weekday: 4, minute: 18 * 60, starts_on: "2026-12-17", place: "Condo court, Bukit Timah", status: "active",
                                                  created_until: "2026-12-31"),
        # Asked for, not answered yet: counts as a request waiting.
        sarah_koh_wednesdays: series(:sarah_koh, weekday: 3, minute: 19 * 60, starts_on: "2026-12-16", place: "Condo court, Tiong Bahru",
                                                 status: "waiting_for_coach", note: "Looking for a regular evening slot.", made: "2026-12-10 20:00")
      }
      # Daniel's holiday skips Sarah Chen's Thursday and Chloe's Saturday inside it.
      { sarah_chen_thursdays: "2026-12-24 18:00", chloe_saturdays: "2026-12-26 11:00" }.each do |key, usual|
        SeriesWeek.create!(recurring_series: @series[key], usual_starts_at: at(usual), status: "skipped", reason: "holiday",
                           coach_holiday: @holiday)
      end
    end

    def series(who, weekday:, minute:, starts_on:, place:, status:, note: nil, made: nil, created_until: nil)
      RecurringSeries.create!(coach_profile: @coach, sport: @tennis, learner: @learners[who], payer: @payers[who],
                              weekday: weekday, start_minute: minute, duration_minutes: 60, starts_on: on(starts_on),
                              location_name: place, student_note_for_coach: note, status: status, rate_cents: HOURLY_RATE_CENTS,
                              lessons_created_until: (on(created_until) if created_until),
                              **(made ? { created_at: at(made) } : {}))
    end

    def lesson(who, from, to = nil, status: "confirmed", via: "chat_card", series: nil, **more)
      starts = at(from)
      ends = to ? at(to) : starts + 1.hour
      Lesson.create!(coach_profile: @coach, sport: @tennis, learner: @learners[who], payer: @payers[who],
                     recurring_series: (@series.fetch(series) if series), series_usual_starts_at: (starts if series),
                     starts_at: starts, ends_at: ends,
                     status: status, created_via: via, rate_cents: HOURLY_RATE_CENTS,
                     cancellation_window_hours: WINDOW_HOURS,
                     reserved_credit_minutes: CREDIT_SERIES.include?(series) ? CREDIT_MINUTES : 0, **more)
    end

    def create_lessons
      kallang = "Kallang Tennis Centre"
      farrer = "Farrer Park Tennis Centre"

      # The sample week, Mon 7 - Sun 13 Dec. Four lessons are still to come; James Wong's late
      # cancellation below is charged.
      lesson(:marcus, "2026-12-12 09:00", location_name: farrer, coach_private_note: "Bring the ball machine")
      # Chloe's lesson as the Lesson-details board draws it.
      lesson(:chloe, "2026-12-12 11:00", series: :chloe_saturdays, via: "series", location_name: "Condo court, East Coast",
                     coach_private_note: "Unit #12-04, tell the guard it's the tennis coach", title: "Chloe's backhand",
                     coach_note_for_student: "Two-handed backhand today. Bring water.",
                     student_note_for_coach: "Chloe has school team trials in January.", court_booker: "student")
      lesson(:priya, "2026-12-13 08:00", via: "student_booking", location_name: kallang)
      @alex_next_sunday = lesson(:alex, "2026-12-13 10:00", via: "student_booking", location_name: farrer)
      @james_wong_cancelled = lesson(:james_wong, "2026-12-12 16:00", status: "cancelled", via: "student_booking")

      # Earlier in December: 20 lessons already charged (these two and the 18 below).
      @charged = []
      @charged << lesson(:alex, "2026-12-06 08:00", status: "completed", via: "student_booking", location_name: kallang, court_booker: "coach")
      @charged << lesson(:priya, "2026-12-01 18:00", status: "completed")
      cast = %i[marcus chloe priya alex ravi_nair sarah_chen james_wong]
      n = 0
      { 1 => [ 17, 19, 20 ], 2 => [ 7, 8, 9, 17, 18, 19, 20 ], 3 => [ 17, 18, 19, 20 ], 5 => [ 7, 8, 9, 10 ] }.each do |day, hours|
        hours.each do |hour|
          @charged << lesson(cast[n % cast.size], format("2026-12-%02d %02d:00", day, hour), status: "completed")
          n += 1
        end
      end

      # Later in December, from the Schedule-week board.
      { ravi_mondays: [ :ravi_nair, "Condo court, Novena", %w[2026-12-14 2026-12-21 2026-12-28], 19 ],
        sarah_chen_thursdays: [ :sarah_chen, "Condo court, Bukit Timah", %w[2026-12-17 2026-12-31], 18 ] }.each do |key, (who, place, days, hour)|
        days.each { lesson(who, "#{_1} #{hour}:00", series: key, via: "series", location_name: place) }
      end
      %w[2026-12-19 2027-01-02].each do
        lesson(:chloe, "#{_1} 11:00", series: :chloe_saturdays, via: "series", location_name: "Condo court, East Coast")
      end

      # November, the best month: 39 one-hour lessons (Mon-Thu, 5-9 pm) at S$80 and one 90-minute one (S$120).
      [ 2, 3, 4, 5, 9, 10, 11, 12, 16, 17 ].each do |day|
        (17..(day == 17 ? 19 : 20)).each { @charged << lesson(:alex, format("2026-11-%02d %02d:00", day, _1), status: "completed") }
      end
      @charged << lesson(:marcus, "2026-11-07 07:00", "2026-11-07 08:30", status: "completed")

      # October: a smaller month, so "best month" has to pick the highest.
      [ 17, 18, 19 ].each { @charged << lesson(:alex, format("2026-10-05 %02d:00", _1), status: "completed") }
    end

    # The credit behind the lessons paid with credit: each payer bought exactly the hours their
    # booked lessons take. Nothing is left, so the weeks a series adds later go on the card, and a
    # lesson cancelled free puts its hour back.
    def create_credit
      bought = at(CREDIT_BOUGHT_AT)
      Lesson.where(coach_profile: @coach).where("reserved_credit_minutes > 0").group_by(&:payer).each do |payer, lessons|
        batch = CreditBatch.create!(payer: payer, coach_profile: @coach, sport: @tennis, source: "package",
                                    minutes: lessons.sum(&:reserved_credit_minutes), added_at: bought,
                                    expires_on: Credits.today(bought) + 52.weeks)
        lessons.each do |lesson|
          status = { "completed" => "used", "cancelled" => "returned", "declined" => "returned" }.fetch(lesson.status, "reserved")
          CreditUse.create!(credit_batch: batch, lesson: lesson, minutes: lesson.reserved_credit_minutes, status: status)
        end
      end
    end

    def create_requests_and_cancellations
      kallang = "Kallang Tennis Centre"
      # James Wu asked for Tue 15 Dec 6:00 pm first; Priya Lim asked for the same hour after him.
      lesson(:james_wu, "2026-12-15 18:00", status: "waiting_for_coach", via: "student_booking", location_name: kallang,
                        student_note_for_coach: "First lesson. I'd like to work on my serve.", created_at: at("2026-12-09 10:00"))
      lesson(:priya, "2026-12-15 18:00", status: "waiting_for_coach", via: "student_booking", location_name: kallang,
                    created_at: at("2026-12-11 09:00"))

      # Alex asks to move his Sun 13 Dec 10:00 am lesson to 7:00 am.
      RescheduleRequest.create!(lesson: @alex_next_sunday, requested_by: @users[:alex], new_starts_at: at("2026-12-13 07:00"),
                                new_ends_at: at("2026-12-13 08:00"), scope: "this_lesson", status: "waiting",
                                student_note_for_coach: "Family lunch came up, sorry.", created_at: at("2026-12-12 07:30"))

      Cancellation.create!(lesson: @james_wong_cancelled, cancelled_by: @users[:james_wong], reason: "student",
                           inside_window: true, cancelled_at: at("2026-12-12 08:30"))
    end

    # Money in Daniel's wallet, after HiCoach's fee: every lesson charged before Sat 12 Dec 8:45 am
    # (each lesson's end time) and James Wong's late cancellation (when he cancelled), plus the
    # 28 Nov package. 652056 earned, 503456 withdrawn = 148600.
    def create_money
      CoachEarning.create!(coach_profile: @coach, amount_cents: 160_000, source: "package_upfront", earned_at: at("2026-11-28 10:00"))
      @charged.each do |lesson|
        CoachEarning.create!(coach_profile: @coach, lesson: lesson, amount_cents: Fees.coach_receives_cents(lesson.price_cents),
                             source: "lesson_charge", earned_at: lesson.ends_at)
      end
      cancellation = @james_wong_cancelled.cancellation
      CoachEarning.create!(coach_profile: @coach, lesson: @james_wong_cancelled, amount_cents: Fees.coach_receives_cents(@james_wong_cancelled.price_cents),
                           source: "cancellation_charge", earned_at: cancellation.cancelled_at)
      Withdrawal.create!(coach_profile: @coach, amount_cents: 503_456, requested_at: at("2026-12-05 21:00"),
                         paid_on: on("2026-12-06"), status: "paid")
    end

    # Three chats for the Messages tab, each [who wrote, when, what]. Daniel has read them all, so
    # Home's count of unread messages stays 0. Nobody has a WhatsApp number (a made-up one could open
    # a stranger's chat), so the WhatsApp button stays off.
    CHATS = {
      priya: [
        [ :coach, "2026-12-09 17:10", "Hi Priya, bring the new racket on Monday and we'll try it." ]
      ],
      marcus: [
        [ :student, "2026-12-10 19:40", "Hi Daniel, can I bring a friend to try a lesson next week?" ],
        [ :coach, "2026-12-10 19:55", "Sure. Tell me which day suits you both and I'll send a lesson for it." ]
      ],
      lisa: [
        [ :student, "2026-12-11 18:05", "Hi Daniel, is Saturday's lesson still on if it rains in the morning?" ],
        [ :coach, "2026-12-11 18:20", "Hi Lisa, yes. If the court is wet I'll message you by 10." ],
        [ :student, "2026-12-12 08:30", "Great, see you at 11." ]
      ]
    }.freeze

    def create_chats
      CHATS.each do |who, messages|
        chat = Conversation.create!(coach_profile: @coach, person: @users[who])
        messages.each do |as, time, text|
          sender = as == :coach ? @users[:daniel] : @users[who]
          Chat::Post.new(chat, sender: sender, as: as.to_s, text: text, now: at(time)).call
        end
        chat.update!(coach_read_at: at(messages.last[1]) + 5.minutes)
      end
    end
  end
end
