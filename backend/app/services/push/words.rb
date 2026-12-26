module Push
  # What each kind of notice says on the phone, the app address it opens, and whether it is an alarm
  # (spec, "Slice 8's choices": the words of a push are the app's or hicoach.app's words for that change,
  # written on the server). The app shows them as they come and works out no words of its own.
  #
  # The address is one of two shapes:
  #   "/schedule?show=requests", "/my/lessons/<id>"   a screen of the app's router
  #                    (mobile/lib/app/router.dart); "/my/..." is the student side
  #   "https://hicoach.app/account/card"   a page of the student's website, the one the urgent email
  #                    opens (WebAddress: the test site's own address until cutover). The app opens it
  #                    through mobile/lib/app/web_links.dart, or hands it to the browser.
  #
  # Every kind is pushed but one: lesson_cancelled_account_off, because the spec keeps it to the app
  # ("Accounts that are switched off"). It has words all the same, for the list of notices (piece 12,
  # NoticeList), which shows every kind with these words. This file has the words for what waits on an
  # answer, the urgent kinds and the rain notice (piece 3); the rest are in words/, by family (piece 5a).
  # A kind whose lesson, class or report is gone by the time the words are built gives nil: nothing to push.
  #
  # Alarm: a coach's request or report (and the daily briefing, whose words are Reminders::Briefing's).
  # Everything else, and anything a student is sent, is an ordinary notice. A request's first notice
  # comes without the alarm between 10 pm and 8 am, unless the lesson starts within 3 hours, and while
  # the coach has snoozed (spec, "Slice 8's choices", At night and Snooze); the alarm then comes with
  # the next reminder. It is the server that decides: on Android an alarm goes as a data-only message
  # the app shows full-screen (Push::Fcm).
  #
  # Channel: the Android notice channel the push shows in (the app makes the four at start,
  # mobile/lib/core/push/push_phone.dart), so a person can quiet one kind on the phone; the app also
  # reads it to know what to load again when a push comes in while it is open:
  #   "requests"   Requests and alarms: the coach's alarms, and whatever waits on this person's answer
  #                (a disagreement, the coach's request to move a lesson, a student's urgent kinds)
  #   "reminders"  Reminders: the reminder schedule, the lesson reminder, the briefing (pieces 6 and 7)
  #   "messages"   Messages: chat messages (piece 5b)
  #   "other"      Other: everything else (the rain notice, a coach told of a lost payment, every notice
  #                that only tells)
  class Words
    include Requests
    include Lessons
    include Classes
    include Money
    include People
    include OtherParents

    NEVER = %w[lesson_cancelled_account_off].freeze
    COACH_ALARMS = %w[booking_requested series_requested reschedule_requested student_weather_reported no_show_reported
                      lesson_hold_lost].freeze
    # The reminder kind (Reminders::Thing) of each coach alarm, for the night rule.
    REMINDER_KINDS = { "booking_requested" => "booking", "series_requested" => "series", "reschedule_requested" => "reschedule",
                       "student_weather_reported" => "weather", "no_show_reported" => "no_show",
                       "lesson_hold_lost" => "lost_hold" }.freeze
    URGENT = (Emails::Urgent::KINDS + Emails::UrgentClass::KINDS + Emails::Urgent::PACKAGE_KINDS).freeze
    # Not alarms, but each asks this person for an answer.
    ANSWER = %w[lesson_disagreed reschedule_proposed lesson_link_sent].freeze
    KINDS = (Notification::KINDS - NEVER).freeze
    # Can say the coach's reason for cancelling.
    REASONED = %w[lesson_cancelled_by_coach class_cancelled].freeze
    CHANNELS = %w[requests reminders messages other].freeze

    # Who each kind is recorded for, as its Notify.record calls send it: only the coach, both sides, or
    # (every other kind) only the student's side: the student, a parent of the child, the one who pays.
    COACH_ONLY = %w[booking_requested series_requested reschedule_requested student_weather_reported no_show_reported
                    rain_before_lesson link_confirmed link_taken link_declined link_expired class_joined class_taken class_left
                    class_too_few lesson_cancelled_by_student lesson_charge_disputed lesson_dispute_returned lesson_dispute_lost payout_paid
                    payout_failed package_bought no_show_withdrawn review_left week_sent_as_link package_charge_disputed
                    package_dispute_returned package_dispute_lost fee_change fee_change_cancelled
                    calendar_quiet lesson_not_paid_yet lesson_paid_later payout_held payout_released student_refund_failed
                    bank_account_changed].freeze
    BOTH_SIDES = %w[lesson_hold_lost lesson_hold_failed lesson_disagreed class_place_lost class_month_lost reschedule_accepted
                    reschedule_declined reschedule_lapsed no_show_accepted lesson_disagreement_answered
                    lesson_disagreement_files_added lesson_disagreement_decided lesson_changed_by_hicoach calendar_event_restored
                    calendar_access_lost google_calendar_connected whatsapp_number_changed
                    student_holiday_set student_holiday_changed student_holiday_removed lesson_cancelled_account_off].freeze
    # Told to the coach and the family alike, and about no one lesson: the coach's own says to_coach.
    SAYS_TO_COACH = %w[student_holiday_set student_holiday_changed student_holiday_removed calendar_access_lost
                       google_calendar_connected whatsapp_number_changed].freeze

    REQUESTS = "/schedule?show=requests".freeze

    def self.pushed?(kind) = KINDS.include?(kind)

    # [:coach], [:student] or [:coach, :student].
    def self.sides(kind)
      if COACH_ONLY.include?(kind) then %i[coach]
      elsif BOTH_SIDES.include?(kind) then %i[coach student]
      else %i[student]
      end
    end

    # The Message for this notice, or nil when it isn't pushed, or what it is about is gone.
    def self.for(notification)
      return unless pushed?(notification.kind)

      new(notification).message
    end

    # What a phone shows, also a locked one that anyone can read: the notice without the coach's reason for cancelling
    # and the bank or the card with its last digits. The app's list of notices and the emails keep both.
    def self.for_phone(notification)
      words = self.for(notification) or return

      words.with(body: new(notification).unlocked_only_left_out(words.body))
    end

    def initialize(notification)
      @notification = notification
      @kind = notification.kind
      @lesson = notification.lesson
      @data = notification.data
    end

    # as_sent: false gives them as they would be written now, for a page that says how things stand (Student::Home).
    # hours: true names the hour of each lesson a holiday gave back, for the email.
    def message(as_sent: true, hours: false)
      @hours = hours
      words = URGENT.include?(@kind) && !coach? ? email : send(@kind)
      return unless words

      title, body, address = words
      # The lesson page's words (page_intro) say it already.
      body = Payments::TakenEarly.said(body, @lesson, whose: (@lesson.payer_id == user.id ? "your" : "#{payer}'s")) if @lesson && !coach? && body.match?(Payments::TakenEarly::NOTHING_CHARGED)
      # "New student" reads "the student" (Copy.first_name), which can open a title or a sentence.
      title = title.sub(/\Athe student\b/, "The student")
      body = body.gsub(/(\A|[.?!] )the student\b/, '\1The student')
      # The words as they were sent (Notify.record keeps them): a lesson or class moved since, or a price
      # or report changed, doesn't change what an earlier notice said. Older rows have none and read as
      # what they are about is now. The address still opens what the notice is about as it is now.
      title, body = @notification.title, @notification.body if as_sent && @notification.title
      request = coach? && COACH_ALARMS.include?(@kind)
      # A request that doesn't ring (at night, snoozed) still waits on the coach: it keeps its channel.
      Message.new(kind: @kind, title: title, body: body, address: address, alarm: request && ring?, channel: channel(request),
                  expires_at: expires_at, notice: @notification.id)
    end

    def unlocked_only_left_out(body)
      body = body.sub(@data["bank_account"], "bank account") if @data["bank_account"]
      body = body.sub(" (#{@data['card']})", "") if @kind == "card_stopped"
      before, after = body.split(/(?<=\.) [^.]+'s reason: /, 2) if REASONED.include?(@kind)
      return body unless after

      why = @lesson ? @lesson.cancellation&.coach_why : group_class&.cancelled_why
      # A reason that isn't the one kept now: where it ends isn't known, so nothing after it is said.
      rest = after.delete_prefix(why).delete_prefix(".").strip if why && after.start_with?(why)
      [ before, rest.presence ].compact.join(" ")
    end

    # "coach" or "student": the side of the app the notice is for, as its address is.
    def side = coach? ? "coach" : "student"

    private

    # Whether a coach's first notice rings, judged at the moment it was recorded: not while the coach has
    # snoozed, and at night only when a reminder could go then too (Reminders::Schedule.allowed?): in the
    # last 3 hours before the lesson, or for a weather report, whose reminders come every 10 minutes at
    # any hour. A no-show report has no lesson ahead, so it never rings at night.
    def ring?
      asked = @notification.created_at
      snoozed = coach_profile.requests_snoozed_until
      return false if snoozed && snoozed > asked

      thing = Reminders::Thing.new(kind: REMINDER_KINDS.fetch(@kind), record: nil, user_id: @notification.user_id,
                                   made_at: asked, lesson_at: lesson_at(asked), stop_at: nil)
      Reminders::Schedule.allowed?(thing, asked)
    end

    # A request's notice is useful until the request runs out, and one to approve a payment, or of rain, until it is
    # over; every other for a day, or until the time it names has passed.
    def expires_at = answer_by || @notification.over_at || [ named_time, @notification.created_at + USEFUL_FOR ].compact.min

    # The words are as they were when it was recorded, so sent late this one would tell of a time that has gone: when a
    # booked lesson starts, or by when a card is asked for.
    def named_time
      case @kind
      when "booking_accepted", "reschedule_accepted" then @lesson&.starts_at
      when "child_lesson_changed" then (@lesson&.starts_at if %w[booked moved].include?(@data["change"]))
      when "lesson_card_missing" then @data["add_by"] && Time.zone.parse(@data["add_by"])
      end
    end

    # When the request the notice is about runs out; nil when it is about none, or the request to move is closed.
    def answer_by
      case @kind
      when "booking_requested" then @lesson.answer_by
      when "series_requested" then series.answer_by
      when "reschedule_requested", "reschedule_proposed" then waiting_move&.answer_by
      when "student_weather_reported" then (@lesson || class_place).student_weather_report.answer_by
      when "no_show_reported" then (@lesson || class_place).no_show_report.answer_by
      when "lesson_hold_lost" then (@lesson.starts_at if coach?)
      when "lesson_link_sent" then @lesson.starts_at
      end
    end

    # The other side's request to move the lesson that still waits, the newest.
    def waiting_move
      return @waiting_move if defined?(@waiting_move)

      @waiting_move = @lesson.reschedule_requests.where(status: "waiting").where.not(requested_by_id: @notification.user_id)
                             .order(:created_at).last
    end

    # When the lesson a coach's request is about starts, as Reminders::Waiting counts it: a booking's
    # soonest offered time still ahead, a weekly request's first lesson, a request to move's lesson or
    # new time, whichever is sooner. nil for a no-show report.
    def lesson_at(asked)
      case @kind
      when "booking_requested" then @lesson.times.map(&:starts_at).select { _1 > asked }.min || @lesson.starts_at
      when "series_requested" then series.first_starts_at
      when "reschedule_requested" then [ @lesson.starts_at, at("starts_at") ].min
      when "no_show_reported" then nil
      else @lesson ? @lesson.starts_at : class_starts
      end
    end

    def channel(request)
      return "requests" if request || ANSWER.include?(@kind) || (URGENT.include?(@kind) && !coach?)

      "other"
    end

    # Whether the notice is the coach's, not the student's or parent's: the side Notify recorded, or for
    # a row from before that, worked out from what the notice is about.
    def coach?
      return @coach if defined?(@coach)

      sides = Words.sides(@kind)
      @coach = if @notification.side then @notification.side == "coach"
      elsif sides.one? then sides.first == :coach
      elsif SAYS_TO_COACH.include?(@kind) then @data["to_coach"] == true
      elsif coach_profile then coach_profile.user_id == @notification.user_id
      else only_a_coach?
      end
    end

    # An older row whose lesson or series is gone: the coach's when the person has no student side.
    def only_a_coach?
      user.coach_profile.present? && !user.learners.exists? && !user.guardian_links.exists?
    end

    def user = @notification.user
    def series = @notification.recurring_series
    def learner = @lesson&.learner || series&.learner

    # The coach the notice is about.
    def coach_profile
      @lesson&.coach_profile || series&.coach_profile || group_class&.coach_profile || @notification.coach_holiday&.coach_profile
    end

    def coach_first = Copy.first_name(coach_profile.user.name)

    def group_class
      return @group_class if defined?(@group_class)

      id = @data["group_class_id"] || (@data["record_id"] if @data["record_type"] == "GroupClass")
      @group_class = (GroupClass.find_by(id: id) if id)
    end

    # A time or a date of the notice's data, in Singapore time.
    def at(key) = Time.zone.parse(@data.fetch(key))
    def on(key) = Date.iso8601(@data.fetch(key))

    # The lesson's screen, on the side the notice is for.
    def lesson_screen = coach? ? "/lessons/#{@lesson.id}" : "/my/lessons/#{@lesson.id}"
    def class_screen(id = group_class.id) = coach? ? "/classes/#{id}" : "/my/classes/#{id}"
    # wanted: the time the person couldn't have, which the page suggests others near.
    def booking_page(wanted)
      "/my/coaches/#{coach_profile.slug}/book?#{Student::BookingPage.wanted_query(wanted, (@lesson || series).duration_minutes)}"
    end

    # What to do about a request that came to nothing, and where: "Pick another time on Daniel's booking page.". Another
    # time for a skipped week is picked on that week's page, while it still can be.
    def pick_again(which, wanted)
      week = SkippedWeeks.instead_of(@lesson, user, now: Time.current) if @lesson
      return [ "Pick #{which} time for the skipped week.", "/my/weeks/#{week.id}" ] if week

      [ "Pick #{which} time on #{coach_first}'s booking page.", booking_page(wanted) ]
    end

    # What the coach is told one of their people is called, on a phone that may be locked.
    def short(name) = user.coach_profile.short_name(name)

    # "the lesson with Marcus" for the coach, "your lesson" or "Chloe's lesson" for the family.
    def lesson_ref = coach? ? "the lesson with #{short(learner.name)}" : "#{whose} lesson"

    # In a coach's notice that names a parent: "Chloe's lesson", as they can have several children with the coach. "the
    # lesson" when the student has their own login, and so is the one named.
    def childs_lesson = learner.user_id ? "the lesson" : "#{Copy.first_name(learner.name)}'s lesson"

    # "your" when the person named is the one told, else "Chloe's".
    def named(name) = Family.own_name?(name, user) ? "your" : "#{Family.first_name(name, user)}'s"

    # The urgent email's subject, its lines and the page its button opens, for the person paying.
    def email
      message = Emails::Urgent.message(@notification) or return
      address = if Emails::Urgent::PACKAGE_KINDS.include?(@kind) && message.url == @data["link_url"] then package_link_screen(message.url)
      # The week it names, by the class's id: the link in the email opens the next class once that place is gone.
      elsif @kind == "class_place_given" then "/my/classes/#{@data.fetch('group_class_id')}"
      else message.url
      end
      [ message.subject, message.lines.join(" "), address ]
    end

    # The app's screen for a package link ("https://hicoach.app/p/K7QM4-XP2RD"), which shows the server's own line
    # and its hicoach.app button for the card or the bank. The email keeps the web address.
    def package_link_screen(url) = "/my/package-links/#{URI(url).path.delete_prefix('/p/')}"

    # A coach's requests and reports. Each opens the Requests list, where it is answered, and once it is
    # answered (or has run out) the lesson it was about, as the list no longer has it.
    def answer_screen(waiting) = waiting ? REQUESTS : lesson_screen

    def booking_requested
      when_line = if @lesson.several_times?
        "at one of #{@lesson.times.size} times, the first on #{Copy.day_time(@lesson.times.first.starts_at)}"
      else
        "on #{Copy.day_time(@lesson.starts_at)}"
      end
      instead = " instead of the skipped #{Copy.day(Date.iso8601(@data['skipped_date']))} lesson" if @data["skipped_date"]
      what = @lesson.for_class? ? "a group class of up to #{@lesson.capacity}" : "a lesson"
      [ "Booking request", "#{asked_for(what, @lesson, Family.asker(@lesson))} #{when_line}#{instead}.",
        answer_screen(@lesson.status == "waiting_for_coach") ]
    end

    # "Marcus asked for weekly lessons, Saturdays at 9:00 am, from Sat 19 Dec.", or "asked for a weekly group
    # class of up to 4, Saturdays at ...".
    def series_requested
      first = Time.zone.parse(@data.fetch("starts_at"))
      # Accepted, it opens the first lesson; declined, there is none.
      lesson = series.lessons.order(:starts_at).first unless series.status == "waiting_for_coach"
      address = if series.status == "waiting_for_coach" then REQUESTS
      else lesson ? "/lessons/#{lesson.id}" : "/schedule"
      end
      what = series.for_class? ? "a weekly group class of up to #{series.capacity}" : "weekly lessons"
      [ series.for_class? ? "Weekly class request" : "Weekly lesson request",
        "#{asked_for(what, series, series.payer)}, #{Copy.weekday_plural(first.to_date.cwday)} at #{Copy.time(first)}, " \
        "from #{Copy.day(first)}.", address ]
    end

    # "Lisa asked for a lesson for Chloe": who asked, and whose it is when that is someone else.
    def asked_for(what, record, asker)
      learner = record.learner
      return "#{short(learner.name)} asked for #{what}" if asker.nil? || learner.user_id == asker.id

      "#{short(asker.name)} asked for #{what} for #{short(learner.name)}"
    end

    def reschedule_requested
      request = waiting_move
      who = Copy.first_name((request&.requested_by || @lesson.learner).name)
      [ "Reschedule request", "#{who} asked to move #{childs_lesson} on #{Copy.day_time(@lesson.starts_at)} to #{new_time}.",
        answer_screen(request) ]
    end

    def student_weather_reported
      report = (@lesson || class_place)&.student_weather_report or return
      unless @lesson
        words = GroupClasses::StudentWeatherWords.new(report, now: Time.current)
        return [ "Weather report", "#{words.notice_line} #{words.answer_by_line}", report.answerable? ? REQUESTS : class_screen ]
      end

      who = Copy.first_name(report.reported_by.name)
      line = if report.stopped_at
        "#{who} reported that weather stopped play at #{Copy.time(report.stopped_at)} in #{childs_lesson} on #{Copy.day(@lesson.starts_at)}."
      else
        "#{who} asks you to cancel #{childs_lesson} on #{Copy.day_time(@lesson.starts_at)} for the weather."
      end
      [ "Weather report", "#{line} #{Coach::LessonDetailLines.student_weather_answer_by(report)}", answer_screen(report.answerable?) ]
    end

    def no_show_reported
      report = (@lesson || class_place)&.no_show_report or return
      answer_by = @lesson ? Coach::LessonDetailLines.no_show_answer_by(report) : GroupClasses::NoShowWords.new(report).answer_by_line
      [ "No-show report", "#{Copy.first_name(report.reported_by.name)} reported that you didn't show up for #{no_show_of}. #{answer_by}",
        no_show_screen(report) ]
    end

    # What a no-show report is about, for the coach: "the lesson on Sat 12 Dec, 11:00 am" or "Chloe's lesson on ...", or
    # "Mira's place in Saturday beginners on Sat 12 Dec, 9:00 am", or the class alone when it is the reporter's own place.
    def no_show_of
      return "#{childs_lesson} on #{Copy.day_time(@lesson.starts_at)}" if @lesson

      whose = "#{Copy.first_name(@data.fetch('learner_name'))}'s place in " unless class_place&.no_show_report&.about_own_place?
      "#{whose}#{class_title} on #{Copy.day_time(class_starts)}"
    end

    def no_show_screen(report)
      return REQUESTS if report.answerable?

      @lesson ? lesson_screen : class_screen
    end

    # The student's place in a class the notice is about.
    def class_place
      return @class_place if defined?(@class_place)

      @class_place = (GroupClassPlace.find_by(id: @data["place_id"]) if @data["place_id"])
    end

    # Only the coach's: the student's is the urgent email's words.
    def lesson_hold_lost
      on = Copy.day_time(@lesson.starts_at)
      what = @data["out_of_reach"] ? "HiCoach can't reach the bank to hold #{payer}'s payment for #{childs_lesson} on #{on}. Nothing is wrong with #{payer}'s card." :
                                     "#{payer}'s card can't be held for #{childs_lesson} on #{on} any more."
      [ "Payment not held",
        "#{what} " \
        "#{Coach::LessonDetailLines.lost_hold_answer_by(@lesson)}",
        answer_screen(LostHold.answerable.exists?(lesson_id: @lesson.id)) ]
    end

    # Either side can open a disagreement; the other is told. Neither side's is an alarm, because the
    # coach's pop-up leaves disagreements out.
    def lesson_disagreed
      by = Copy.first_name(@data["by"])
      return class_disagreed(by) unless @lesson

      if coach?
        [ "Disagreement", "#{by} disagrees about #{childs_lesson} on #{Copy.day_time(@lesson.starts_at)}. Send your side, then HiCoach decides.",
          answer_screen(Disagreement.for_coach_to_answer.exists?(lesson_id: @lesson.id)) ]
      else
        [ "Disagreement", "#{by} disagrees about #{whose} lesson on #{Copy.day_time(@lesson.starts_at)}. Send your side, then HiCoach decides.",
          "/my/lessons/#{@lesson.id}/disagreement" ]
      end
    end

    # The student's, from the coach.
    def reschedule_proposed
      coach = Copy.first_name(@lesson.coach_profile.user.name)
      [ "#{coach} asked to move a lesson", "#{coach} asked to move #{whose} lesson on #{Copy.day_time(@lesson.starts_at)} to #{new_time}.",
        "/my/lessons/#{@lesson.id}" ]
    end

    # The coach's side of the urgent kinds a coach is told of too.

    # Why a hold failed: Airwallex couldn't be reached (Payments::OutOfReach), the payer hadn't approved it with their
    # bank, or couldn't while HiCoach was closed, or anything else.
    def not_held(name)
      if @data["out_of_reach"] then "HiCoach couldn't reach the bank to hold #{name}'s payment"
      elsif @data["approval_shut"] then "#{name}'s payment couldn't be approved while HiCoach was closed"
      elsif @data["not_approved"] then "#{name}'s payment wasn't approved in time"
      else "#{name}'s payment couldn't be held"
      end
    end

    # What the coach reads about the money of a lesson or place lost for its payment: only what is known.
    def money_of_lost(name)
      return CardPayment::STILL_CHECKING if @data["checking"]

      "Nothing was charged#{our_fault(name)}." unless @data["taken_settled"]
    end

    def our_fault(name) = (", and nothing is wrong with #{name}'s card" if @data["out_of_reach"])
    def third_time = "It was the third time#{" a payment couldn't be held" if @data["not_approved"]}"

    def lesson_hold_failed
      why = @data["no_card"] && !@data["card_failed"] && !@data["not_approved"] ? "#{payer} has no card saved" : not_held(payer)
      line = "#{why}, so the lesson with #{short(@lesson.learner.name)} on #{Copy.day_time(@lesson.starts_at)} " \
             "is cancelled. #{money_of_lost(payer)}"
      line += " #{third_time}, so the weekly lessons have stopped too." if @data["series_ended"]
      [ "Lesson on #{Copy.day(@lesson.starts_at)} is cancelled", line, "/lessons/#{@lesson.id}" ]
    end

    def class_place_lost
      name = Copy.first_name(@data.fetch("learner_name"))
      line = "#{not_held(payer = Copy.first_name(@data.fetch('payer_name')))}, so #{name}'s " \
             "place in #{@data.fetch('title')} on #{Copy.day_time(Time.zone.parse(@data.fetch('starts_at')))} is given up."
      money = money_of_lost(payer) if @data["out_of_reach"] || @data["checking"]
      line += " #{money}" if money
      if @data["for_everyone"]
        line += " #{name} started it, so the #{@data['weekly_ended'] ? 'entire series' : 'class'} is cancelled for everyone."
      elsif @data["weekly_ended"]
        line += " #{third_time}, so #{name} is out of the weekly class."
      end
      line += " #{name} keeps the other weeks." if @data["keeps_other_weeks"]
      [ "Class place given up", line, "/classes/#{@data.fetch('group_class_id')}" ]
    end

    def class_month_lost
      month = Date.iso8601(@data.fetch("month")).strftime("%B")
      [ "Class place given up",
        "#{month} wasn't paid for in time, so #{Copy.first_name(@data.fetch('learner_name'))}'s place in #{@data.fetch('title')} is given up.",
        "/classes/#{@data.fetch('group_class_id')}" ]
    end

    # "Rain near Farrer Park Tennis Centre in the last hour", "Before your 9:00 am lesson with Marcus.":
    # the rain card's words (Rain::Notices.open_for).
    def rain_before_lesson
      event = @lesson || group_class or return
      [ Copy.rain_check_line(event.location_name, true), Copy.rain_notice_line(event),
        @lesson ? "/lessons/#{@lesson.id}" : "/classes/#{event.id}" ]
    end

    def payer = Copy.first_name(@lesson.payer.name)

    # "your", or "Chloe's" for a parent.
    def whose(person = learner) = Emails.whose(person, @notification.user)

    # The time a request to move a lesson asks for, as the student's Home says it: "Sun 20 Dec, 10:00 am",
    # "one of 3 new times", or with the later lessons a series change moves.
    def new_time
      times = Array(@data["times"])
      return "one of #{times.size} new times" if times.size > 1

      with_later(Copy.day_time(Time.zone.parse(@data.fetch("starts_at"))), @data["scope"], @data["until_on"])
    end

    # "Sun 20 Dec, 10:00 am, and every later lesson with it" for a change to a weekly lesson.
    def with_later(line, scope, until_on)
      case scope
      when "all_later" then "#{line}, and every later lesson with it"
      when "until" then "#{line}, and the lessons up to #{Copy.day(until_on.is_a?(String) ? Date.iso8601(until_on) : until_on)} with it"
      else line
      end
    end
  end
end
