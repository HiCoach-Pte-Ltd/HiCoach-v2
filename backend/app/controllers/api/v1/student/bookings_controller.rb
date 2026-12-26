module Api
  module V1
    module Student
      # Booking a coach from the app (piece A6): the same services and words as hicoach.app's booking page
      # (Web::BookingPagesController). The coach is found by their address; an unknown one, the login's
      # own, or one whose account is switched off (Identity::Access) is "not found". Trying custom times and
      # asking for the details step are each counted on their own, as on the website, so neither stops
      # the booking itself.
      class BookingsController < StudentController
        before_action :find_coach
        before_action -> { ::Student::App::Booking.check_open!(page) }, only: %i[custom details place]
        rescue_from ::Requests::Refused, with: :refused

        # GET /api/v1/student/coaches/:slug/booking {length, wanted: a time, or times, the person couldn't have}
        def show
          render json: ::Student::App::Booking.screen(page)
        end

        # GET /api/v1/student/coaches/:slug/booking/custom {day, starts, minutes}
        def custom
          raise ::Requests::Refused.new("book_custom_off", Copy.refusal("book_custom_off")) unless @coach.custom_times

          time = ::Student::CustomTimePage.new(@coach, current_user, now: Time.current, day: params[:day], starts: params[:starts], minutes: params[:minutes])
          render json: ::Student::App::Booking.custom(time)
        end

        # GET /api/v1/student/coaches/:slug/booking/details {as POST, but a new child's name and the place's words}
        def details
          render json: ::Student::App::Booking.details(page, book(learner_id: params[:learner_id]), repeat: book_repeat?, custom: custom_param, class_size: params[:class_size])
        end

        # POST /api/v1/student/coaches/:slug/booking/place {ticket, session}: the place picked, with the
        # coach's distance charge for it, before asking. Nothing is saved.
        def place
          pick = ::Places::Chosen.read(@coach, params[:ticket], by: current_user, now: Time.current, session: params[:session])
          render json: { name: pick.name, address: pick.place.address, charge_cents: pick.quote.cents, shown: ::Requests::Book.place_shown(@coach),
                         charge_line: Copy.surcharge_booking_line(@coach, pick.quote, classes: ::Student::BookingPage.classes?(@coach)) }
        end

        # POST /api/v1/student/coaches/:slug/booking: the website's form, as JSON. shown_cents and shown: the details step's,
        # place_shown: the place's shown, sent back as they came.
        def create
          @asked = book(learner_id: params[:learner_id], child_name: text_param(:child_name), child_birth_year: params[:child_birth_year],
                        location_name: text_param(:location_name), court_booker: text_param(:court_booker),
                        title: text_param(:title), note: text_param(:note),
                        place_session: params[:place_session], location_detail: text_param(:location_detail), again: true,
                        shown_cents: params[:shown_cents], shown: text_param(:shown), place_shown: text_param(:place_shown))
          render json: ::Student::App::Booking.sent(@asked.call, @coach, current_user, now: Time.current)
        end

        private

        def find_coach
          @coach = CoachProfile.find_by(slug: params[:coach_slug]) || CoachProfileOldSlug.find_by(slug: params[:coach_slug])&.coach_profile
          not_found("coach_not_found") if @coach.nil? || @coach.user_id == current_user.id || !::Identity::Access.bookable?(@coach)
        end

        def page = @page ||= ::Student::BookingPage.new(@coach, current_user, now: Time.current, length: params[:length],
                                                                          wanted: read_times(params[:wanted]).compact)

        def book(**more)
          ::Requests::Book.new(current_user, @coach, times: times_param, length: params[:length], now: Time.current, custom: custom_param,
                                                     sport_id: params[:sport_id], repeat: book_repeat?, class_size: params[:class_size],
                                                     place_ticket: params[:place_ticket], place_charge_cents: params[:place_charge_cents],
                                                     promo_code: text_param(:promo_code), **more)
        end

        def book_repeat? = ActiveModel::Type::Boolean.new.cast(params[:repeat]) || false

        # A custom time as Requests::Book reads it; nil when there is none.
        def custom_param
          { day: params[:day], starts: params[:starts], minutes: params[:minutes] } if params.key?(:day)
        end

        # A Time for each start sent, nil for one that can't be read (Book refuses it).
        def times_param = read_times(params[:times])

        def read_times(values)
          Array(values).first(50).map do |value|
            Time.zone.iso8601(value) if value.is_a?(String)
          rescue ArgumentError
            nil
          end
        end

        def rate_count = action_name.presence_in(%w[custom details])

        # A card is needed first or was declined, or a lesson is unpaid: web_url is hicoach.app's card page; the app opens "Your card".
        def refused(error)
          web_url = (::Student::App::Booking.card_url(@coach) if %w[card_needed card_declined payment_owed].include?(error.code))
          asking = ::Student::App::Booking.asking(page, @asked, weekly: book_repeat?, card: ::Student::CardPage.new(current_user, now: Time.current)) if error.code == "card_needed"
          render json: { error: { code: error.code, message: error.message, web_url: web_url, asking: asking }.compact }, status: error.http_status
        end
      end
    end
  end
end
