module Student
  # What the student's home (hicoach.app/home) shows (spec, "Student side, 8 Dec 2026"): the next
  # lesson, what waits for them, what waits for their coach, the lessons and group classes of the
  # next 4 weeks, and their coaches (Agenda). Every sentence is written here; the view shows it as given.
  # A card's title, whose it is, its place and its time block are the app's (App::Cards), so a lesson is
  # worded the same on Home, on the Lessons tab and in the app (12 Dec 2026).
  class Home
    # A lesson or class as a card: what it is ("Tennis with Daniel"), whose it is ("Chloe", or nil), its
    # place, its time block, and the page it opens. when_line: what the time block can't say
    # ("Wednesdays at 7:00 pm, from Wed 16 Dec", "Mon 28 Dec, 9:00 am or 2 other times"), or nil.
    # detail: what is asked or waited for, said in place of the place, or nil.
    Item = Data.define(:title, :who, :place, :block, :when_line, :detail, :path)
    # The block at the card's left, as the app draws it: "Today" or "Sat 19 Dec", "11:00 am", "1 h".
    Block = Data.define(:day, :time, :length)
    # Someone with nothing booked, nothing waiting and no coach yet; and a home with nothing booked soon.
    NEW_TITLE = "No lessons yet".freeze
    NEW_LINE = "Open the link your coach sent you, or ask them for their HiCoach booking page.".freeze
    # The app's Home for someone with no coach at all (HasCoach; slice 11, gap choice 3), with the button to
    # Find a coach (Recommended: Claude's choice, 14 Dec 2026).
    FIND_LINE = "Find a coach, or open your coach's link.".freeze

    # Whether Home offers "Find a coach": only to someone who has no coach yet (HasCoach).
    def self.find_coach?(user) = !HasCoach.call(user)

    # A weekly class's week opens a page of its own for someone who doesn't come every week.
    def self.class_path(group_class, every_week)
      group_class.weekly? && !every_week ? GroupClasses::Page.week_path(group_class) : "/g/#{group_class.shared_code}"
    end
    # One of the student's coaches: where to book and to message them, and the credit the student
    # has with them, a line for each sport ("3 h of tennis credit, expires 1 Oct").
    # closed_line: said in place of "Book" and "Message" for a coach who can't be booked now.
    # review: "Rate Daniel" or "Change your review" (ReviewPage.link), once a lesson has been taught; or nil.
    CoachCard = Data.define(:name, :first_name, :photo_url, :booking_path, :chat_path, :credit_lines, :renewals, :closed_line, :review)
    # A package of theirs and whether it renews by itself: the button turns that off or on (a form
    # posted to path), or, with no saved card, takes them to add one (a link). id: the purchase's; renews: whether it
    # renews by itself now.
    Renewal = Data.define(:id, :renews, :line, :button, :path, :post)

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
      @waiting_for_you ||= @agenda.disagreements.map { disagreement_item(_1) } + @agenda.open_links.map { link_item(_1) } +
                           @agenda.coach_moves.map { reschedule_item(_1, from_coach: true) }
    end

    # The student's own requests the coach hasn't answered: bookings, weekly lessons, new times.
    def waiting_for_coach
      @waiting_for_coach ||= @agenda.requests.map { request_item(_1) } + @agenda.own_moves.map { reschedule_item(_1, from_coach: false) }
    end

    # The skipped weeks of the weekly lessons that another time can be picked for (SkippedWeeks),
    # earliest first: "Daniel is away. Pick another time by Sat 23 Jan." The card's time block already says
    # "No lesson", so the sentence doesn't.
    def skipped_weeks
      @skipped_weeks ||= @agenda.skipped_weeks.map do |week|
        item(cards.skipped_week(week),
             detail: "#{SkippedWeekPage.reason(week, @user).upcase_first} Pick another time by #{Copy.day(week.pick_by)}.")
      end
    end

    def coaches
      @coaches ||= @agenda.coaches.map do |coach|
        name = coach.user.name
        CoachCard.new(name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
                      booking_path: "/#{coach.slug}", chat_path: "/chat/#{coach.slug}", credit_lines: credit_lines(coach),
                      renewals: renewals(coach), closed_line: (Copy.refusal("coach_off") unless Identity::Access.bookable?(coach)),
                      # shortcut: three small queries a coach card; batch them if a family ever has many coaches.
                      review: ReviewPage.link(@user, coach, now: @now))
      end
    end

    # The waiting lists of full classes they are on, for classes still to come, soonest first.
    def waiting_lists
      @waiting_lists ||= @agenda.waits.map { wait_item(_1) }
    end

    # Nothing booked, nothing waiting and no coach yet.
    def empty?
      waiting_lists.empty? && upcoming.empty? && waiting_for_you.empty? && waiting_for_coach.empty? && skipped_weeks.empty? && coaches.empty?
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

    private

    def upcoming = @upcoming ||= @agenda.upcoming.map { item(cards.booked(_1)) }

    # The app's cards, each with the page it opens on hicoach.app.
    def cards = @cards ||= App::Cards.new(@user, now: @now, web: true)

    # The card's title, whose it is, place, time block and page; the rest is hicoach.app's.
    def item(card, when_line: nil, detail: nil)
      Item.new(title: card[:title], who: card[:who], place: card[:place],
               block: Block.new(day: card[:day], time: card[:time], length: card[:length]),
               when_line: when_line, detail: detail, path: card[:path])
    end

    def wait_item(wait)
      series = wait.record.group_class_series
      item(cards.wait(wait), when_line: ("Every #{series.weekday_name}, #{Copy.time(wait.group_class.starts_at)}" if series),
                             detail: "Full. You get a place when one opens and you're next.")
    end

    def coach_first_name(coach) = Copy.first_name(coach.user.name)

    def disagreement_item(lesson)
      item(cards.disagreement(lesson), detail: "#{coach_first_name(lesson.coach_profile)} disagrees about this lesson. Send your side.")
    end

    def link_item(link)
      item(cards.link(link), when_line: series_line(link.recurring_series, link.first_lesson.starts_at),
                             detail: "#{coach_first_name(link.coach_profile)} sent you this lesson. Confirm it to book it.")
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
      card = cards.request(request)
      return item(card, when_line: request_when(record, request.series), detail: request_detail(record)) if record.is_a?(Lesson)

      item(card, when_line: series_line(record, request.starts_at), detail: "#{coach_first_name(record.coach_profile)} hasn't confirmed yet.")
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
      item(from_coach ? cards.coach_move(request) : cards.own_move(request), detail: detail)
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

    def renewal(purchase, title)
      path = "/account/packages/#{purchase.id}/auto_renew"
      if purchase.auto_renew
        Renewal.new(id: purchase.id, renews: true, line: "Your #{title} renews automatically.", button: "Turn off", path: "#{path}_off", post: true)
      elsif @user.usable_card(Credits.today(@now))
        Renewal.new(id: purchase.id, renews: false, line: "Your #{title} doesn't renew automatically.", button: "Turn on", path: "#{path}_on", post: true)
      else
        Renewal.new(id: purchase.id, renews: false, line: "Your #{title} doesn't renew automatically.", button: "Add a card to turn it on",
                    path: "/account/card", post: false)
      end
    end
  end
end
