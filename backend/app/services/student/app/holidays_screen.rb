module Student
  module App
    # "Holidays" as the app shows it (piece A9, 3; spec, "Student holidays"): hicoach.app's page
    # (HolidaysPage), and its two review pages (HolidayReview, HolidayChangeReview), every sentence and
    # label as they write them. The app works nothing out: it shows these and sends back the dates.
    class HolidaysScreen
      def initialize(user, now:)
        @page = HolidaysPage.new(user, now: now)
      end

      def call
        rows = @page.rows
        people = @page.people
        { title: @page.title, intro: @page.intro,
          holidays: rows.map { holiday(_1) },
          none_line: (@page.none_line if rows.empty?),
          none_hint: (@page.none_hint if rows.empty? && people.any?),
          nobody_line: (@page.nobody_line if people.empty?),
          add: (add(people) if people.any?),
          earliest_day: @page.today,
          words: { first_day: @page.first_day_label, last_day: @page.last_day_label, change: @page.change_label,
                   remove: @page.remove_label },
          web_url: WebAddress.url(HolidaysPage::PATH.delete_prefix("/")) }
      end

      # The review before a holiday is set.
      def self.review(review)
        { title: review.title, away_line: review.away_line, warning: review.warning, lines: review.lines.map(&:to_h),
          nothing_line: review.nothing_line, resume_lines: review.resume_lines, told_line: review.told_line,
          button: review.button, back_label: review.back_label,
          starts_on: review.starts_on, ends_on: review.ends_on, learner_ids: review.learner_ids,
          shown: review.shown }
      end

      # The review before a holiday is removed or its dates are changed. removing: the button is the
      # Danger one, as cancelling a lesson is.
      def self.change_review(review, holiday)
        { id: holiday.id, title: review.title, intro_lines: review.intro_lines, warning: review.warning,
          lines: review.lines.map(&:to_h), nothing_line: review.nothing_line,
          rejoins: review.rejoins.map { { line: _1.line, label: review.rejoin_label, web_url: _1.url } },
          resume_lines: review.resume_lines, told_line: review.told_line,
          button: review.button, removing: review.starts_on.nil?, keep_label: review.keep_label,
          starts_on: review.starts_on, ends_on: review.ends_on, seen_starts_on: review.was[0], seen_ends_on: review.was[1],
          shown: review.shown }
      end

      private

      # may_change: every holiday listed can be changed and removed by the login, also one a coach set
      # (Joshua, 9 Dec 2026). first_day_stays: it has started, so a change keeps its first day.
      def holiday(row)
        { id: row.id, dates: row.dates, who: row.who, set_by_line: row.set_by_line, starts_on: row.starts_on,
          ends_on: row.ends_on, first_day_stays: row.first_day_stays, may_change: true }
      end

      # The form that adds one. ask_who: false with one person, who is then away without being picked.
      def add(people)
        { title: @page.add_title, who_label: @page.who_label, ask_who: @page.ask_who?,
          people: people.map { { id: _1.id, name: _1.name, ticked: _1.ticked } }, button: @page.see_label }
      end
    end
  end
end
