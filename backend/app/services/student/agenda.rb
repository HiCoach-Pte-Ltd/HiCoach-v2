module Student
  # What a student's or parent's home and lessons are made of: the records, with no words. The website
  # (Home) and the phone app (App::Home, App::ComingUp) both read it, so they always show the same
  # lessons. It covers everything the login pays for, and every lesson of a child it is a parent of,
  # whoever booked it (Family). Every list is earliest first.
  class Agenda
    WEEKS_AHEAD = 4

    # A booking the coach hasn't answered. record: its Lesson, or the RecurringSeries of a weekly request
    # from the booking page, which has no lesson until the coach accepts. series: the weekly request, or
    # nil for a single lesson.
    Request = Data.define(:record, :series, :starts_at)
    # A place in line for a full class: the class it shows, the next one of a weekly class.
    Wait = Data.define(:record, :group_class)

    def initialize(user, now:)
      @user = user
      @now = now
    end

    # The confirmed lessons (Lesson) and group class places (GroupClassPlace) of the next 4 weeks that
    # haven't ended, soonest first. Two at the same time go by the student's name, so the list never swaps them.
    def upcoming
      @upcoming ||= (confirmed_lessons.map { [ _1.starts_at, _1 ] } + class_places.map { [ _1.group_class.starts_at, _1 ] })
                    .sort_by { |starts_at, booked| [ starts_at, booked.learner.name, booked.id ] }.map(&:last)
    end

    # The one Home shows as the next: the first of those, past a lesson or class weather stopped while it is still on.
    def next_up = upcoming.find { !self.class.stopped?(_1) }

    # The rest of upcoming, after the next one. One that somebody asked to move is under what waits, and not here again.
    def later = (upcoming - [ next_up ]).reject { moving?(_1) }

    # Whether weather stopped it partway: a Lesson, or the class of a GroupClassPlace.
    def self.stopped?(booked) = (booked.is_a?(Lesson) ? booked.weather_report : booked.group_class.weather_stopped_at).present?

    # Lessons, and places in group classes, the coach disagrees about, while the family can still send their side.
    def disagreements
      asked = Disagreement.undecided.where(side: "coach", replied_at: nil)
      places = Family.places(@user).confirmed.where(id: asked.for_classes.select(:group_class_place_id))
                     .includes(:learner, group_class: [ :sport, :group_class_series, { coach_profile: :user } ])
      lessons.where(id: asked.for_lessons.select(:lesson_id)).order(:starts_at).to_a + places.sort_by { [ _1.starts_at, _1.id ] }
    end

    # Lesson links still open that this login may confirm: sent to them, or claimed by them.
    def open_links
      @open_links ||= begin
        mine = waiting_links.where("lesson_links.claimed_by_id = :id OR lessons.payer_id = :id OR recurring_series.payer_id = :id", id: @user.id)
        mine.select do |link|
          lesson = link.first_lesson
          LessonLinks::Page.open?(link, lesson, @now) && LessonLinks::Page.for_user?(link, lesson, @user)
        end.sort_by { _1.first_lesson.starts_at }
      end
    end

    # Lesson links for a child of theirs that wait for the other parent, who pays: this login sees them and can't answer.
    def other_parents_links
      @other_parents_links ||= begin
        children = Family.child_ids(@user)
        theirs = waiting_links.where(lessons: { learner_id: children }).or(waiting_links.where(recurring_series: { learner_id: children }))
        theirs.select { LessonLinks::Page.open?(_1, _1.first_lesson, @now) && LessonLinks::Page.other_parent(_1, _1.first_lesson, @user) }
              .sort_by { _1.first_lesson.starts_at }
      end
    end

    # The coach's requests to move a lesson, for the family to answer.
    def coach_moves = moves.first

    # The family's own (the login's, or the other parent's), which the coach hasn't answered.
    def own_moves = moves.last

    # Whether somebody asked to move this lesson (one of upcoming) and waits for an answer: a list then shows it
    # once, with what was asked. A class place has no such request.
    def moving?(record) = moves.flatten.any? { _1.lesson_id == record.id }

    # The bookings the coach hasn't answered. A weekly request is one, not one for each of its weeks.
    def requests
      waiting = lessons.where(status: "waiting_for_coach").where("starts_at > ?", @now).order(:starts_at)
                       .includes(:recurring_series, :booking_times)
      one_off, weekly = waiting.partition { _1.recurring_series&.status != "waiting_for_coach" }
      firsts = weekly.group_by(&:recurring_series_id).values.map(&:first)
      found = one_off.map { Request.new(record: _1, series: nil, starts_at: _1.starts_at) } +
              firsts.map { Request.new(record: _1, series: _1.recurring_series, starts_at: _1.starts_at) } +
              weekly_requests(except: firsts.map(&:recurring_series_id))
      found.sort_by(&:starts_at)
    end

    # How long hicoach.app's Home says that something asked for wasn't booked.
    NOT_BOOKED_SHOWN = 7.days
    NOT_BOOKED_KINDS = %w[booking_declined series_declined time_taken request_expired].freeze

    # [notice, its Lesson or RecurringSeries] for each request or lesson link that wasn't booked: the coach declined it
    # or didn't answer, or someone else got the time. Until something newer is booked or asked for with the coach.
    # Another time asked for a skipped week isn't here: that week is among the skipped weeks again.
    def not_booked
      notices = Notification.where(user_id: @user.id, kind: NOT_BOOKED_KINDS, created_at: (@now - NOT_BOOKED_SHOWN)..)
                            .includes(lesson: %i[learner sport], recurring_series: %i[learner sport])
      found = notices.filter_map { |notice| (record = notice.lesson || notice.recurring_series) && [ notice, record ] }
                     .select { |_, record| %w[declined cancelled].include?(record.status) && !(record.is_a?(Lesson) && record.make_up?) }
      return found if found.empty?

      newest = [ Lesson, RecurringSeries ].map { _1.where(payer_id: @user.id, coach_profile_id: found.map { |_, record| record.coach_profile_id }).group(:coach_profile_id).maximum(:created_at) }
      found.reject { |notice, record| newest.any? { |made| made[record.coach_profile_id]&.> notice.created_at } }
           .sort_by { |notice, record| [ notice.data["starts_at"].to_s, record.id ] }
    end

    # The skipped weeks of the weekly lessons that another time can be picked for.
    def skipped_weeks = SkippedWeeks.for_user(@user, now: @now)

    # The waiting lists of full classes they are on, for classes still to come.
    def waits
      about = [ :sport, { coach_profile: :user } ]
      rows = Family.waits(@user).waiting.includes(:learner, group_class: about).filter_map do |wait|
        Wait.new(record: wait, group_class: wait.group_class) if wait.group_class.to_come?(@now)
      end
      rows.sort_by { [ _1.group_class.starts_at, _1.record.learner.name, _1.record.id ] }
    end

    # Every coach who has the login or a child of theirs in Students, or the login has a lesson, a weekly request, a lesson link or a class place with, by name.
    # One whose account is switched off stays only while the login has credit with them, so the credit
    # and when it runs out stay in sight; Home then offers no booking or chat with them.
    def coaches
      ids = CoachStudent.where(payer_id: @user.id).or(CoachStudent.where(learner_id: Family.child_ids(@user))).pluck(:coach_profile_id) +
            Family.series(@user).where(status: "waiting_for_coach").pluck(:coach_profile_id) +
            Family.lessons(@user).where(status: Lesson::OPEN_STATUSES + [ "completed" ]).distinct.pluck(:coach_profile_id) +
            Family.places(@user).confirmed.joins(:group_class).distinct.pluck("group_classes.coach_profile_id") +
            CreditBatch.where(payer_id: @user.id).distinct.pluck(:coach_profile_id) +
            open_links.map(&:coach_profile_id)
      CoachProfile.where(id: ids.uniq).includes(:user).select { Identity::Access.bookable?(_1) || credit(_1).any? }
                  .sort_by { _1.user.name }
    end

    # The login's credit with a coach: [sport name, Credits::Balance] for each sport they have some in.
    def credit(coach) = credits.fetch(coach.id, [])

    # What that credit reads as: "3 h of credit until 1 Oct 2027"; with credit in more than one sport each names its own.
    def credit_lines(coach)
      credit = credit(coach)
      credit.map { |sport_name, balance| Credits.short_line(balance, sport_name: (sport_name if credit.many?), now: @now) }
    end

    # The lines on a coach's card: the credit left, or else where the credit went.
    def coach_credit_lines(coach) = credit_lines(coach).presence || [ booked_credit_line(coach) ].compact

    # "Another 3 h is kept for your coming lessons.", under the credit left to book with, as the page after buying says
    # it (PackageLinks::Page); nil with none left or none kept.
    def kept_credit_line(coach)
      minutes = booked_credit(coach).values.sum
      "Another #{Copy.duration(minutes)} is kept for your coming lessons." if minutes.positive? && credit(coach).any?
    end

    # "Your 6 h of credit is on lessons you've booked.", for someone with none left to book with who would think it is
    # gone; nil with some left, or with none on a lesson to come. "booked or asked for" while the coach hasn't
    # answered for some of them, as beside it the package's line has it (Packages::Renew#last_hour_line).
    def booked_credit_line(coach)
      booked = booked_credit(coach)
      asked = " or asked for" if booked.key?("waiting_for_coach")
      "Your #{Copy.credits(booked.values.sum)} is on lessons you've booked#{asked}." if booked.any? && credit(coach).empty?
    end

    private

    # Only links that can still be open (LessonLinks::Page.open?): the answered ones stay for good.
    def waiting_links
      LessonLink.left_joins(:lesson, :recurring_series).includes(:coach_profile, :recurring_series, :lesson)
                .where("lessons.status = 'waiting_for_student' OR recurring_series.status = ?", LessonLinks::Page::OPEN_SERIES)
    end

    # { coach id => their credit }, read once for every coach: Home has a card for each.
    def credits
      @credits ||= begin
        batches = Credits.open_batches_with_all_coaches(payer_id: @user.id, now: @now)
        sports = Sport.where(id: batches.map(&:sport_id).uniq).order(:name).to_a
        batches.group_by(&:coach_profile_id).transform_values do |theirs|
          by_sport = theirs.group_by(&:sport_id)
          sports.filter_map { |sport| [ sport.name, Credits.balance_of(by_sport[sport.id]) ] if by_sport[sport.id] }
        end
      end
    end

    # The minutes of their credit with a coach that lessons to come hold, { lesson status => minutes }. Read once for
    # every coach.
    def booked_credit(coach)
      @booked_credit ||= CreditUse.where(status: "reserved").joins(:credit_batch, :lesson)
                                  .where(credit_batches: { payer_id: @user.id }, lessons: { status: Credits::Settle::BOOKED, ends_at: @now.. })
                                  .group("credit_batches.coach_profile_id", "lessons.status").sum(:minutes)
                                  .each_with_object(Hash.new { {} }) { |((id, status), minutes), all| all[id] = all[id].merge(status => minutes) }
      @booked_credit[coach.id]
    end

    def horizon = @now + WEEKS_AHEAD.weeks

    def lessons = Family.lessons(@user).includes(:sport, :learner, coach_profile: :user)

    def confirmed_lessons = lessons.where(status: "confirmed").where("ends_at > ? AND starts_at < ?", @now, horizon).includes(:weather_report)

    def class_places
      Family.places(@user).confirmed.not_missed.joins(:group_class)
            .where(group_classes: { status: "open" })
            .where("group_classes.ends_at > ? AND group_classes.starts_at < ?", @now, horizon)
            .includes(:learner, group_class: [ :sport, :group_class_series, { coach_profile: :user } ])
    end

    def weekly_requests(except:)
      Family.series(@user).where(status: "waiting_for_coach").where.not(id: except).includes(:sport, :learner, coach_profile: :user)
            .map { Request.new(record: _1, series: _1, starts_at: _1.first_starts_at) }
    end

    # [the coach's, the family's]
    def moves
      @moves ||= begin
        booked = lessons.where(status: "confirmed").where("starts_at > ?", @now)
        RescheduleRequest.where(status: "waiting", lesson_id: booked.select(:id))
                         .includes(:requested_by, :reschedule_request_times, lesson: [ :sport, :learner, { coach_profile: :user } ])
                         .sort_by { _1.lesson.starts_at }
                         .partition { _1.requested_by_id == _1.lesson.coach_profile.user_id }
      end
    end
  end
end
