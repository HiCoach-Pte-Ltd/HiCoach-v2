module Student
  # What the student's home (hicoach.app/home) shows (spec, "Student side, 8 Dec 2026"): the next
  # lesson, what waits for them, what waits for their coach, the lessons and group classes of the
  # next 4 weeks, and their coaches (Agenda). Every sentence is written here; the view shows it as given.
  class Home
    # A lesson or class as a card: what it is, its time block, a line under it (or nil) and the page it
    # opens (or nil). when_line: what the time block can't say ("Wednesdays at 7:00 pm, from Wed 16 Dec",
    # "Mon 28 Dec, 9:00 am or 2 other times"), or nil.
    Item = Data.define(:title, :block, :when_line, :detail, :path)
    # The block at the card's left, as the app draws it: "Today" or "Sat 19 Dec", "11:00 am", "1 h".
    Block = Data.define(:day, :time, :length)
    # Someone with nothing booked, nothing waiting and no coach yet; and a home with nothing booked soon.
    NEW_TITLE = "No lessons yet".freeze
    NEW_LINE = "Open the link your coach sent you, or ask them for their HiCoach booking page.".freeze

    # A weekly class's week opens a page of its own for someone who doesn't come every week.
    def self.class_path(group_class, every_week)
      group_class.weekly? && !every_week ? GroupClasses::Page.week_path(group_class) : "/g/#{group_class.shared_code}"
    end
    # One of the student's coaches: where to book and to message them, and the credit the student
    # has with them, a line for each sport ("3 h of tennis credit, expires 1 Oct").
    # closed_line: said in place of "Book" and "Message" for a coach who can't be booked now.
    CoachCard = Data.define(:name, :first_name, :photo_url, :booking_path, :chat_path, :credit_lines, :renewals, :closed_line)
    # A package of theirs and whether it renews by itself: the button turns that off or on (a form
    # posted to path), or, with no saved card, takes them to add one (a link).
    Renewal = Data.define(:line, :button, :path, :post)

    def initialize(user, now:)
      @user = user
      @now = now
      @agenda = Agenda.new(user, now: now)
    end

    def first_name = Copy.first_name(@user.name)

    # "Sat 12 Dec", beside the greeting.
    def today = Copy.day(@now)

    def nothing_soon_line = "Nothing booked in the next #{Agenda::WEEKS_AHEAD} weeks."

    # The next confirmed lesson or class that hasn't ended, or nil.
    def next_lesson = upcoming.first

    # The confirmed lessons and group classes after the next one, up to 4 weeks from now.
    def later_lessons = upcoming.drop(1)

    # The coach's disagreements about a lesson, lesson links to confirm and the coach's reschedule
    # requests to answer.
    def waiting_for_you
      @waiting_for_you ||= disagreement_items + @agenda.open_links.map { link_item(_1) } + @agenda.coach_moves.map { reschedule_item(_1, from_coach: true) }
    end

    # The student's own requests the coach hasn't answered: bookings, weekly lessons, new times.
    def waiting_for_coach
      @waiting_for_coach ||= @agenda.requests.map { request_item(_1) } + @agenda.own_moves.map { reschedule_item(_1, from_coach: false) }
    end

    # The skipped weeks of the weekly lessons that another time can be picked for (SkippedWeeks),
    # earliest first: "No lesson: Daniel is away. Pick another time by Sat 23 Jan."
    def skipped_weeks
      @skipped_weeks ||= @agenda.skipped_weeks.map do |week|
        series = week.series
        Item.new(title: "Weekly lesson with #{coach_first_name(series.coach_profile)}#{for_line(series.learner)}",
                 block: block(week.starts_at, series.duration_minutes), when_line: nil,
                 detail: "No lesson: #{SkippedWeekPage.reason(week, @user).upcase_first} Pick another time by #{Copy.day(week.pick_by)}.",
                 path: SkippedWeekPage.path(week))
      end
    end

    def coaches
      @coaches ||= @agenda.coaches.map do |coach|
        name = coach.user.name
        CoachCard.new(name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
                      booking_path: "/#{coach.slug}", chat_path: "/chat/#{coach.slug}", credit_lines: credit_lines(coach),
                      renewals: renewals(coach), closed_line: (Copy.refusal("coach_off") unless Identity::Access.bookable?(coach)))
      end
    end

    # The waiting lists of full classes they are on, for classes still to come, soonest first.
    def waiting_lists
      @waiting_lists ||= @agenda.waits.map { wait_item(_1.record, _1.group_class) }
    end

    # Nothing booked, nothing waiting and no coach yet.
    def empty?
      waiting_lists.empty? && upcoming.empty? && waiting_for_you.empty? && waiting_for_coach.empty? && skipped_weeks.empty? && coaches.empty?
    end

    private

    def upcoming
      @upcoming ||= @agenda.upcoming.map { _1.is_a?(Lesson) ? lesson_item(_1, detail: _1.location_name) : class_item(_1) }
    end

    def class_item(place)
      group_class = place.group_class
      Item.new(title: "#{group_class.shown_title} with #{coach_first_name(group_class.coach_profile)}#{for_line(place.learner)}",
               block: block(group_class.starts_at, group_class.duration_minutes), when_line: nil, detail: group_class.location_name,
               path: self.class.class_path(group_class, every_week.include?([ group_class.group_class_series_id, place.learner_id ])))
    end

    # The weekly classes they come to every week: [class series, learner].
    def every_week = @every_week ||= Family.members(@user).confirmed.pluck(:group_class_series_id, :learner_id)

    def wait_item(wait, group_class)
      series = wait.group_class_series
      Item.new(title: "#{group_class.shown_title} with #{coach_first_name(group_class.coach_profile)}#{for_line(wait.learner)}",
               block: block(group_class.starts_at, group_class.duration_minutes),
               when_line: ("Every #{series.weekday_name}, #{Copy.time(group_class.starts_at)}" if series),
               detail: "Full. You get a place when one opens and you're next.", path: "/g/#{group_class.shared_code}")
    end

    def lesson_item(lesson, detail:, when_line: nil)
      Item.new(title: lesson_title(lesson), block: block(lesson.starts_at, lesson.duration_minutes), when_line: when_line,
               detail: detail, path: "/home/lessons/#{lesson.id}")
    end

    def block(starts_at, minutes)
      Block.new(day: App::Words.day(starts_at, @now), time: Copy.time(starts_at), length: Copy.duration(minutes))
    end

    # "Chloe's backhand with Daniel, for Chloe"; a lesson of the student's own names nobody. A
    # weekly request is named the same way.
    def lesson_title(lesson)
      "#{Coach::LessonDetailLines.title(lesson)} with #{coach_first_name(lesson.coach_profile)}#{for_line(lesson.learner)}"
    end

    def coach_first_name(coach) = Copy.first_name(coach.user.name)

    def for_line(learner)
      return "" if learner.user_id == @user.id || learner.name == LessonLinks::Create::NEW_STUDENT

      ", for #{learner.name}"
    end

    def disagreement_items
      @agenda.disagreements.map do |lesson|
        lesson_item(lesson, detail: "#{coach_first_name(lesson.coach_profile)} disagrees about this lesson. Send your side.")
      end
    end

    def link_item(link)
      lesson = link.first_lesson
      Item.new(title: lesson_title(lesson), block: block(lesson.starts_at, lesson.duration_minutes),
               when_line: series_line(link.recurring_series, lesson.starts_at),
               detail: "#{coach_first_name(link.coach_profile)} sent you this lesson. Confirm it to book it.",
               path: "/l/#{link.display_code}")
    end

    # "Wednesdays at 7:00 pm, from Wed 16 Dec" for a weekly lesson, else nil (the time block says it).
    def series_line(series, starts_at)
      return unless series

      local = starts_at.in_time_zone
      "#{Copy.weekday_plural(local.to_date.cwday)} at #{Copy.time(local)}, from #{Copy.day(local)}"
    end

    # A weekly request with no lesson yet opens its own page (WeeklyRequestPage).
    def request_item(request)
      record = request.record
      return lesson_item(record, when_line: request_when(record, request.series), detail: request_detail(record)) if record.is_a?(Lesson)

      Item.new(title: lesson_title(record), block: block(request.starts_at, record.duration_minutes),
               when_line: series_line(record, request.starts_at),
               detail: "#{coach_first_name(record.coach_profile)} hasn't confirmed yet.", path: "/home/requests/#{record.id}")
    end

    # "Mon 28 Dec, 9:00 am or 2 other times" for a request offering several.
    def request_when(lesson, series)
      others = lesson.times.size - 1
      return series_line(series, lesson.starts_at) unless others.positive?

      "#{Copy.day_time(lesson.starts_at)} or #{others} other #{'time'.pluralize(others)}"
    end

    # "Instead of Sat 26 Dec. Daniel hasn't confirmed yet." for another time for a skipped week.
    def request_detail(lesson)
      waiting = "#{coach_first_name(lesson.coach_profile)} hasn't confirmed yet."
      lesson.make_up? ? "Instead of #{Copy.day(lesson.make_up_usual_starts_at)}. #{waiting}" : waiting
    end

    def reschedule_item(request, from_coach:)
      lesson = request.lesson
      coach = coach_first_name(lesson.coach_profile)
      asker = request.requested_by_id == @user.id ? "You" : Copy.first_name(request.requested_by.name)
      detail = from_coach ? "#{coach} asked to move this lesson to #{new_time_line(request)}." :
                            "#{asker} asked to move this lesson to #{new_time_line(request)}. #{coach} hasn't answered yet."
      lesson_item(lesson, detail: detail)
    end

    # "Sun 13 Dec, 7:00 am", or "one of 3 new times" when several are offered.
    def new_time_line(request)
      return "one of #{request.times.size} new times" if request.several_times?

      line = Copy.day_time(request.new_starts_at)
      case request.scope
      when "all_later" then "#{line}, and every later lesson with it"
      when "until" then "#{line}, and the lessons up to #{Copy.day(request.until_on)} with it"
      else line
      end
    end

    # The login's credit with a coach: a line for each sport they have some in.
    def credit_lines(coach)
      @agenda.credit(coach).map { |sport_name, balance| Credits.line(balance, sport_name: sport_name, now: @now) }
    end

    # Their packages with this coach that can still renew (Packages::Renew), with the switch for it.
    # One that has been renewed shows as its renewal. Packages bought before auto-renew was built start
    # off, and the student can turn them on here (Joshua, 11 Dec 2026).
    def renewals(coach)
      PackagePurchase.paid.where(payer_id: @user.id, coach_profile_id: coach.id, renewed_at: nil)
                     .includes(:sport, :package, :credit_batch).order(:paid_at)
                     .select { Packages::Renew.switchable?(_1, now: @now) }
                     .group_by { Copy.package_title(_1.hours, _1.sport.name) }.flat_map do |title, purchases|
        # Two of the same package are told apart by when each was bought.
        purchases.map { renewal(_1, purchases.size > 1 ? "#{title} bought #{Copy.day_time(_1.paid_at)}" : title) }
      end
    end

    def renewal(purchase, title)
      path = "/account/packages/#{purchase.id}/auto_renew"
      if purchase.auto_renew
        Renewal.new(line: "Your #{title} renews automatically.", button: "Turn off", path: "#{path}_off", post: true)
      elsif @user.usable_card(Credits.today(@now))
        Renewal.new(line: "Your #{title} doesn't renew automatically.", button: "Turn on", path: "#{path}_on", post: true)
      else
        Renewal.new(line: "Your #{title} doesn't renew automatically.", button: "Add a card to turn it on",
                    path: "/account/card", post: false)
      end
    end
  end
end
