module Student
  # What the student's home (hicoach.app/home) shows (spec, "Student side, 8 Dec 2026"): the next
  # lesson, what waits for them, what waits for their coach, the lessons and group classes of the
  # next 4 weeks, and their coaches. It covers everything the signed-in login pays for, and every
  # lesson of a child it is a parent of, whoever booked it (Family). Every sentence is written
  # here; the view shows it as given.
  class Home
    WEEKS_AHEAD = 4

    # One line of a list: what it is, when, a line under it (or nil) and the page it opens (or nil).
    Item = Data.define(:title, :when_line, :detail, :path)
    # One of the student's coaches: where to book and to message them, and the credit the student
    # has with them, a line for each sport ("3 h of tennis credit, expires 1 Oct").
    CoachCard = Data.define(:name, :first_name, :photo_url, :booking_path, :chat_path, :credit_lines, :renewals)
    # A package of theirs and whether it renews by itself: the button turns that off or on (a form
    # posted to path), or, with no saved card, takes them to add one (a link).
    Renewal = Data.define(:line, :button, :path, :post)

    def initialize(user, now:)
      @user = user
      @now = now
    end

    def first_name = Copy.first_name(@user.name)

    # The next confirmed lesson or class that hasn't ended, or nil.
    def next_lesson = upcoming.first

    # The confirmed lessons and group classes after the next one, up to 4 weeks from now.
    def later_lessons = upcoming.drop(1)

    # The coach's disagreements about a lesson, lesson links to confirm and the coach's reschedule
    # requests to answer.
    def waiting_for_you
      @waiting_for_you ||= disagreement_items + open_links.map { link_item(_1) } + reschedule_items(from_coach: true)
    end

    # The student's own requests the coach hasn't answered: bookings, weekly lessons, new times.
    def waiting_for_coach
      @waiting_for_coach ||= request_items + reschedule_items(from_coach: false)
    end

    # The skipped weeks of the weekly lessons that another time can be picked for (SkippedWeeks),
    # earliest first: "No lesson: Daniel is away. Pick another time by Sat 23 Jan."
    def skipped_weeks
      @skipped_weeks ||= SkippedWeeks.for_user(@user, now: @now).map do |week|
        series = week.series
        Item.new(title: "Weekly lesson with #{coach_first_name(series.coach_profile)}#{for_line(series.learner)}",
                 when_line: Copy.day_time(week.starts_at),
                 detail: "No lesson: #{SkippedWeekPage.reason(week, @user).upcase_first} Pick another time by #{Copy.day(week.pick_by)}.",
                 path: SkippedWeekPage.path(week))
      end
    end

    def coaches
      @coaches ||= coach_profiles.map do |coach|
        name = coach.user.name
        CoachCard.new(name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
                      booking_path: "/#{coach.slug}", chat_path: "/chat/#{coach.slug}", credit_lines: credit_lines(coach),
                      renewals: renewals(coach))
      end
    end

    # The waiting lists of full classes they are on, for classes still to come, soonest first.
    def waiting_lists
      @waiting_lists ||= begin
        about = [ :sport, { coach_profile: :user } ]
        rows = Family.waits(@user).waiting.includes(:learner, group_class: about, group_class_series: about).filter_map do |wait|
          group_class = wait.group_class || wait.group_class_series.class_to_show(@now)
          [ group_class.starts_at, wait_item(wait, group_class) ] if group_class&.to_come?(@now)
        end
        rows.sort_by(&:first).map(&:last)
      end
    end

    # Nothing booked, nothing waiting and no coach yet.
    def empty?
      waiting_lists.empty? && upcoming.empty? && waiting_for_you.empty? && waiting_for_coach.empty? && skipped_weeks.empty? && coaches.empty?
    end

    private

    def horizon = @now + WEEKS_AHEAD.weeks

    def lessons = Family.lessons(@user).includes(:sport, :learner, coach_profile: :user)

    def upcoming
      @upcoming ||= (lesson_rows + class_rows).sort_by(&:first).map(&:last)
    end

    # [start, item] pairs, so lessons and classes sort together.
    def lesson_rows
      lessons.where(status: "confirmed").where("ends_at > ? AND starts_at < ?", @now, horizon).map do |lesson|
        [ lesson.starts_at, lesson_item(lesson, detail: lesson.location_name) ]
      end
    end

    def class_rows
      places = Family.places(@user).confirmed.joins(:group_class)
                     .where(group_classes: { status: "open" })
                     .where("group_classes.ends_at > ? AND group_classes.starts_at < ?", @now, horizon)
                     .includes(:learner, group_class: [ :sport, :group_class_series, { coach_profile: :user } ])
      every_week = Family.members(@user).confirmed.pluck(:group_class_series_id, :learner_id)
      places.map do |place|
        group_class = place.group_class
        title = "#{group_class.shown_title} with #{coach_first_name(group_class.coach_profile)}#{for_line(place.learner)}"
        [ group_class.starts_at,
          Item.new(title: title, when_line: Copy.day_time(group_class.starts_at), detail: group_class.location_name,
                   path: class_path(group_class, every_week.include?([ group_class.group_class_series_id, place.learner_id ]))) ]
      end
    end

    # A week of a weekly class someone has without coming every week has a page of its own.
    def class_path(group_class, every_week)
      group_class.weekly? && !every_week ? GroupClasses::Page.week_path(group_class) : "/g/#{group_class.shared_code}"
    end

    def wait_item(wait, group_class)
      series = wait.group_class_series
      Item.new(title: "#{group_class.shown_title} with #{coach_first_name(group_class.coach_profile)}#{for_line(wait.learner)}",
               when_line: series ? "Every #{series.weekday_name}, #{Copy.time(group_class.starts_at)}" : Copy.day_time(group_class.starts_at),
               detail: "Full. You get a place when one opens and you're next.", path: "/g/#{group_class.shared_code}")
    end

    def lesson_item(lesson, detail:, when_line: Copy.day_time(lesson.starts_at))
      Item.new(title: lesson_title(lesson), when_line: when_line, detail: detail, path: "/home/lessons/#{lesson.id}")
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

    # Links still open that this login may confirm: sent to them, or claimed by them.
    def open_links
      mine = LessonLink.left_joins(:lesson, :recurring_series)
                       .where("lesson_links.claimed_by_id = :id OR lessons.payer_id = :id OR recurring_series.payer_id = :id",
                              id: @user.id)
                       .includes(:coach_profile, :recurring_series, :lesson)
      mine.select do |link|
        lesson = link.first_lesson
        LessonLinks::Page.open?(link, lesson, @now) && LessonLinks::Page.for_user?(link, lesson, @user)
      end.sort_by { _1.first_lesson.starts_at }
    end

    # Lessons the coach disagrees about, while the family can still send their side.
    def disagreement_items
      ids = Disagreement.undecided.where(side: "coach", replied_at: nil).select(:lesson_id)
      lessons.where(id: ids).order(:starts_at).map do |lesson|
        lesson_item(lesson, detail: "#{coach_first_name(lesson.coach_profile)} disagrees about this lesson. Send your side.")
      end
    end

    def link_item(link)
      lesson = link.first_lesson
      Item.new(title: lesson_title(lesson), when_line: series_or_day(link.recurring_series, lesson.starts_at),
               detail: "#{coach_first_name(link.coach_profile)} sent you this lesson. Confirm it to book it.",
               path: "/l/#{link.display_code}")
    end

    # "Wednesdays at 7:00 pm, from Wed 16 Dec" for a weekly lesson, else "Wed 16 Dec, 7:00 pm".
    def series_or_day(series, starts_at)
      return Copy.day_time(starts_at) unless series

      local = starts_at.in_time_zone
      "#{Copy.weekday_plural(local.to_date.cwday)} at #{Copy.time(local)}, from #{Copy.day(local)}"
    end

    # A weekly request is one line, not one for each of its weeks.
    def request_items
      waiting = lessons.where(status: "waiting_for_coach").where("starts_at > ?", @now).order(:starts_at)
                       .includes(:recurring_series, :booking_times)
      one_off, weekly = waiting.partition { _1.recurring_series&.status != "waiting_for_coach" }
      firsts = weekly.group_by(&:recurring_series_id).values.map(&:first)
      rows = (one_off + firsts).map do |lesson|
        series = lesson.recurring_series if weekly.include?(lesson)
        [ lesson.starts_at, lesson_item(lesson, when_line: request_when(lesson, series), detail: request_detail(lesson)) ]
      end
      (rows + weekly_request_rows(except: weekly.map(&:recurring_series_id))).sort_by(&:first).map(&:last)
    end

    # "Mon 28 Dec, 9:00 am or 2 other times" for a request offering several.
    def request_when(lesson, series)
      others = lesson.times.size - 1
      return series_or_day(series, lesson.starts_at) unless others.positive?

      "#{Copy.day_time(lesson.starts_at)} or #{others} other #{'time'.pluralize(others)}"
    end

    # "Instead of Sat 26 Dec. Daniel hasn't confirmed yet." for another time for a skipped week.
    def request_detail(lesson)
      waiting = "#{coach_first_name(lesson.coach_profile)} hasn't confirmed yet."
      lesson.make_up? ? "Instead of #{Copy.day(lesson.make_up_usual_starts_at)}. #{waiting}" : waiting
    end

    # A weekly request made on the coach's booking page has no lesson until the coach accepts, so
    # its line opens the request's own page (WeeklyRequestPage).
    def weekly_request_rows(except:)
      Family.series(@user).where(status: "waiting_for_coach").where.not(id: except)
            .includes(:sport, :learner, coach_profile: :user).map do |series|
        first = series.first_starts_at
        [ first, Item.new(title: lesson_title(series), when_line: series_or_day(series, first),
                          detail: "#{coach_first_name(series.coach_profile)} hasn't confirmed yet.",
                          path: "/home/requests/#{series.id}") ]
      end
    end

    # from_coach: the coach's requests, for the family to answer; else the family's own, which the
    # coach hasn't answered (the login's, or the other parent's).
    def reschedule_items(from_coach:)
      booked = lessons.where(status: "confirmed").where("starts_at > ?", @now)
      requests = RescheduleRequest.where(status: "waiting", lesson_id: booked.select(:id))
                                  .includes(:requested_by, :reschedule_request_times, lesson: [ :sport, :learner, { coach_profile: :user } ])
      requests.select { (_1.requested_by_id == _1.lesson.coach_profile.user_id) == from_coach }
              .sort_by { _1.lesson.starts_at }.map { reschedule_item(_1, from_coach: from_coach) }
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
      sports = Sport.where(id: CreditBatch.where(payer_id: @user.id, coach_profile_id: coach.id).select(:sport_id)).order(:name)
      sports.filter_map do |sport|
        balance = Credits.balance(payer_id: @user.id, coach_profile_id: coach.id, sport_id: sport.id, now: @now)
        Credits.line(balance, sport_name: sport.name, now: @now)
      end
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

    # Every coach the login has a lesson, a weekly request, a lesson link or a class place with, by name.
    def coach_profiles
      ids = CoachStudent.where(payer_id: @user.id).pluck(:coach_profile_id) +
            Family.series(@user).where(status: "waiting_for_coach").pluck(:coach_profile_id) +
            Family.lessons(@user).where(status: Lesson::OPEN_STATUSES + [ "completed" ]).distinct.pluck(:coach_profile_id) +
            Family.places(@user).confirmed.joins(:group_class).distinct.pluck("group_classes.coach_profile_id") +
            CreditBatch.where(payer_id: @user.id).distinct.pluck(:coach_profile_id) +
            open_links.map(&:coach_profile_id)
      CoachProfile.where(id: ids.uniq).includes(:user).sort_by { _1.user.name }
    end
  end
end
