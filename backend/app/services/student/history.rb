module Student
  # "Lesson history", hicoach.app/home/history (spec, "Lesson history", Joshua, 11 Dec 2026): the
  # lessons and group classes that went ahead, and the booked ones that were cancelled, newest first,
  # 20 to a page under the month they were in. It covers what the home covers: what the login pays for,
  # and everything of a child it is a parent of (Family). Every sentence is written here; the view
  # shows it as given.
  #
  # A lesson is here once it has ended. One cancelled with a charge is here at once, so whoever paid can
  # see why. A request or a lesson link nobody accepted was never a lesson, so it is left out.
  class History
    PATH = "/home/history".freeze
    PER_PAGE = 20
    LAST_PAGE = 1000

    # title and who: the app's words ("Tennis with Daniel", "Chloe"; App::Words), as on Home and Lessons. When the other
    # parent paid, who says so too: "Chloe · Paid by Rachel" (PaymentLine#other_payer).
    # id and path: the lesson and its own page. class_id and path: a class and the page that says it has ended and
    # what was paid; nil for one with no page to show (class_page).
    # cost: "S$80", "1 credit used, 9 left" or "Cancelled" (PaymentLine#short), or nil. The lesson's page has the whole line.
    Item = Data.define(:id, :class_id, :when_line, :title, :who, :cost, :path) do
      # What credit paid, or why it was cancelled, is too long to stand beside the lesson: it goes under it.
      def cost_under? = cost.to_s.match?(/credit|\. |n't /)
    end
    Month = Data.define(:name, :items)

    # Cancelled while it still waited for an answer: a lesson link the coach took back, or a request
    # inside a holiday. A lesson from before 9 Dec 2026 has no events and counts as booked. Asked of each
    # lesson found, so only its own events are read and not everybody's: written with EXISTS, PostgreSQL
    # reads every lesson's events for each page once a family has a few hundred lessons.
    NEVER_ACCEPTED = <<~SQL.squish.freeze
      lessons.status = 'cancelled'
      AND (SELECT 1 FROM lesson_events WHERE lesson_events.lesson_id = lessons.id AND lesson_events.kind = 'made'
           AND lesson_events.data ->> 'status' LIKE 'waiting%' LIMIT 1) IS NOT NULL
      AND (SELECT 1 FROM lesson_events WHERE lesson_events.lesson_id = lessons.id AND lesson_events.kind = 'accepted' LIMIT 1) IS NULL
    SQL

    # Whether a lesson's own page leads back here: it has ended, or it was cancelled with a charge.
    def self.lists?(lesson, now:) = past_lessons(Lesson.where(id: lesson.id), now).exists?

    def self.past_lessons(lessons, now)
      lessons.left_joins(:cancellation)
             .where("lessons.ends_at <= :now OR cancellations.reason = 'weather' OR (cancellations.inside_window AND cancellations.reason IN (:late))",
                    now: now, late: Admin::Students::BY_STUDENT)
             .where("lessons.status IN ('completed', 'confirmed') OR (lessons.status = 'cancelled' AND cancellations.reason NOT IN (:never))",
                    never: Admin::Students::NEVER_BOOKED)
             .where.not(NEVER_ACCEPTED)
    end

    def initialize(user, now:, page: 1)
      @user = user
      @now = now
      @page = page.to_i.clamp(1, LAST_PAGE)
    end

    # [start, Lesson or GroupClassPlace] for this page, newest first.
    def records = rows.first(PER_PAGE)

    # The number of the page before these in time, or nil.
    def older_page = (@page + 1 if rows.size > PER_PAGE)

    def months
      @months ||= records.group_by { |starts_at, _| month(starts_at) }
                      .map { |name, found| Month.new(name: name, items: found.map { |_, record| item(record) }) }
    end

    def none_line
      @page == 1 ? "Nothing here yet. A lesson is listed here once it has ended." : "There are no older lessons."
    end

    def older_path = ("#{PATH}?page=#{older_page}" if older_page)

    def newer_path
      return if @page == 1

      @page == 2 ? PATH : "#{PATH}?page=#{@page - 1}"
    end

    private

    # "December", or "December 2025" in another year than this one.
    def month(starts_at)
      local = starts_at.in_time_zone
      local.strftime(local.year == @now.in_time_zone.year ? "%B" : "%B %Y")
    end

    # [start, record] for this page, and one more to know whether there is an older page.
    def rows
      @rows ||= begin
        found = newest(lessons, "lessons.starts_at", Lesson) + newest(places, "group_classes.starts_at", GroupClassPlace)
        page = found.sort_by { |starts_at, _, id| [ -starts_at.to_f, id ] }.drop((@page - 1) * PER_PAGE).first(PER_PAGE + 1)
        records = records_of(page)
        page.map { |starts_at, _, id| [ starts_at, records.fetch(id) ] }
      end
    end

    # The start, kind and id of as many as this page could need.
    def newest(records, starts_at, kind)
      id = "#{kind.table_name}.id"
      records.order(Arel.sql("#{starts_at} DESC, #{id}")).limit(@page * PER_PAGE + 1).pluck(Arel.sql(starts_at), Arel.sql(id))
             .map { |start, key| [ start, kind, key ] }
    end

    def records_of(page)
      ids = page.group_by(&:second).transform_values { |rows| rows.map(&:last) }
      people = { coach_profile: :user }
      lessons = Lesson.where(id: ids[Lesson]).includes(:sport, :learner, people, *PaymentLine::LESSON_RECORDS)
      places = GroupClassPlace.where(id: ids[GroupClassPlace])
                              .includes(:learner, { group_class: [ :sport, :group_class_series, :accepted_no_shows, people ] }, *PaymentLine::PLACE_RECORDS)
      (lessons.to_a + places.to_a).index_by(&:id)
    end

    def lessons = self.class.past_lessons(Family.lessons(@user), @now)

    # A place asked for and never had has no cancelled_at. A child both parents had in the class, one after the
    # other, is in it once: the place they were in with, else the one given up late that is paid for,
    # else the last one given up.
    def places
      Family.places(@user).joins(:group_class).where(group_classes: { status: %w[open cancelled], ends_at: ..@now })
            .where("group_class_places.status = 'confirmed' OR (group_class_places.status = 'cancelled' AND group_class_places.cancelled_at IS NOT NULL)")
            .where("NOT EXISTS (SELECT 1 FROM group_class_places other WHERE other.group_class_id = group_class_places.group_class_id " \
                   "AND other.learner_id = group_class_places.learner_id AND other.id <> group_class_places.id " \
                   "AND (other.status = 'confirmed' OR (group_class_places.status = 'cancelled' AND group_class_places.late_charge_cents IS NULL " \
                   "AND (other.late_charge_cents IS NOT NULL OR other.cancelled_at > group_class_places.cancelled_at))))")
    end

    def item(record)
      lesson = record.is_a?(Lesson)
      event = lesson ? record : record.group_class
      payment = PaymentLine.new(record, @user)
      path = lesson ? "/home/lessons/#{record.id}" : class_page(record)
      Item.new(id: (record.id if lesson), class_id: (event.id if path && !lesson), when_line: Copy.day_time(event.starts_at),
               title: lesson ? App::Words.lesson(record) : App::Words.group_class(event),
               who: [ App::Words.who(record.learner, @user), payment.other_payer ].compact.join(" · ").presence,
               cost: payment.short,
               path: path)
    end

    # A weekly class's page for one week (GroupClasses::Linked) is only there for a week that ran. A place given up
    # has none: the page would say it is too late to join.
    def class_page(place)
      group_class = place.group_class
      return unless place.status == "confirmed" && (!group_class.weekly? || group_class.status == "open")

      ::Student::Home.class_path(group_class, false)
    end
  end
end
