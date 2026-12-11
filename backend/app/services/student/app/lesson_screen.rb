module Student
  module App
    # A lesson's own page in the app. It is hicoach.app's page (LessonPage) with fewer words: the day, the
    # length and whose lesson it is are at the top and not said again below.
    class LessonScreen
      def initialize(page, user, now:)
        @page = page
        @lesson = page.lesson
        @user = user
        @now = now
      end

      def call
        { id: @lesson.id, status: @page.status_word, booked: @page.booked?, when: when_line, title: Words.lesson(@lesson),
          who: [ Words.who(@lesson.learner, @user), Copy.duration(@lesson.duration_minutes) ].compact.join(", "),
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          alerts: [ @page.approve_line, @page.lost_hold_line, @page.approve_booking_line ].compact,
          lines: [ @page.intro, @page.weather_line, @page.no_show_line, @page.make_up_line ].compact,
          rows: rows.map { |label, value, maps_url| { label: label, value: value, maps_url: maps_url } },
          notes: notes, buttons: Changes.buttons(@page), coach_request: Changes.coach_request(@page.request_card),
          own_request: Changes.own_request(@page.own_request_card) }
      end

      private

      def coach = @page.coach
      def offers_several? = @lesson.status == "waiting_for_coach" && @lesson.several_times?

      def when_line
        return "#{@lesson.times.size} times offered" if offers_several?

        "#{Words.day(@lesson.starts_at, @now)}, #{Copy.time(@lesson.starts_at)}"
      end

      # [label, value, the address that opens the map].
      def rows
        [
          ([ "Times", @lesson.times.map { Copy.day_time(_1.starts_at) }.join("; ") ] if offers_several?),
          ([ "Repeats", @page.repeats_line ] if @page.weekly?),
          [ "Place", @lesson.location_name || "Agree with #{@page.coach_first_name}", Places.maps_url(@lesson) ],
          ([ "Court", court ] if court),
          ([ "Paid by", @page.other_payer.name ] if @page.other_payer),
          *price_rows,
          ([ "Payment", @page.payment_line ] if @page.payment_line)
        ].compact
      end

      def court
        case @lesson.court_booker
        when "student" then "You book it"
        when "coach" then "#{@page.coach_first_name} books it"
        end
      end

      # A booking that asks for a group class has the price for each number of students instead.
      def price_rows
        return GroupClasses::AskedFor.student_rows(@lesson, @page.coach_first_name) if @lesson.for_class? && @lesson.status == "waiting_for_coach"

        [ ([ "Distance charge", Copy.money(@lesson.surcharge_cents) ] if price && @lesson.surcharge_cents.positive?), ([ "Price", price ] if price) ]
      end

      # How a lesson still to be paid is paid: "1 h of credit", "S$80", or "30 min of credit, S$40". A past
      # lesson has what was really paid instead (payment_line), and one that isn't happening has neither.
      def price
        return if @page.payment_line || %w[cancelled declined].include?(@lesson.status)

        payment = Lessons::Payment.new(@lesson, now: @now, confirming: @user)
        credit = payment.credit_minutes
        return Copy.money(@lesson.price_cents) if credit.zero?

        [ Copy.credits(credit), (Copy.money(payment.lesson_part_cents) if payment.lesson_part_cents.positive?) ].compact.join(", ")
      end

      def notes
        [ [ "From #{@page.coach_first_name}", @page.note_for_student ],
          [ "From #{@page.other_payer ? Copy.first_name(@page.other_payer.name) : 'you'}", @page.note_for_coach ] ]
          .filter_map { |label, text| { label: label, text: text } if text }
      end
    end
  end
end
