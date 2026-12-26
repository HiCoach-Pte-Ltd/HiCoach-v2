module LessonLinks
  # The student declines a lesson link (spec, "A lesson the coach sends, 11 Dec 2026"). A weekly
  # lesson is declined whole. It can't be undone: the link closes (Close, link_declined), its page
  # then says it was declined, and the coach is told in the app (link_declined). Nothing is charged
  # and nobody gets a penalty point; no reason is asked.
  #
  # A link moves out of waiting once: confirmed (Confirm), declined (here), withdrawn by the coach,
  # taken by another booking, or closed at its end (Expire). Each checks Page.open? inside the
  # coach's CoachLock, so a decline and a confirm at the same moment leave one outcome, and a
  # second decline is refused without telling the coach again.
  #
  # Only the account that may confirm the link may decline it (Page.for_user?): whoever claimed it,
  # else the payer the coach picked, else, for a new student's unclaimed link, anyone signed in.
  # Declining claims nothing. No money moves here: a link has no hold until Confirm places one.
  class Decline
    # shown: what the page said, sent back (Page#decline_shown); nil from an older app, and then nothing is compared.
    def initialize(link, user, now:, shown: nil)
      @link = link
      @user = user
      @now = now
      @shown = shown
      @coach = link.coach_profile
    end

    # Raises Requests::Refused (link_closed, link_own, link_other_account, shown_changed).
    def call
      CoachLock.with(@coach) do
        @link.reload
        lesson = @link.first_lesson
        refuse("link_closed") unless Page.open?(@link, lesson, @now)
        refuse("link_own") if @user.id == @coach.user_id
        refuse("link_other_account") unless Page.for_user?(@link, lesson, @user)

        Shown.check!(@shown, Page.new(@link, @user, now: @now).decline_shown, Copy.refusal("decline_money_changed"))
        Close.call(lesson, kind: "link_declined", now: @now, by: @user)
        tell_coach(lesson)
      end
    end

    # "Lisa declined the lesson on Tue 16 Dec, 5:00 pm." / "Lisa declined the weekly lesson,
    # Tuesdays at 5:00 pm."
    def self.coach_line(link, lesson, who)
      starts_at = lesson.starts_at.in_time_zone
      name = Copy.first_name(who.name)
      if link.recurring_series
        "#{name} declined the weekly lesson, #{Copy.weekday_plural(starts_at.to_date.cwday)} at #{Copy.time(starts_at)}."
      else
        "#{name} declined the lesson on #{Copy.day_time(starts_at)}."
      end
    end

    private

    def tell_coach(lesson)
      series = @link.recurring_series
      Notify.record(user: @coach.user, kind: "link_declined", lesson: (lesson unless series), series: series,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, learner_name: lesson.learner.name,
                            payer_name: @user.name, line: self.class.coach_line(@link, lesson, @user) })
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
