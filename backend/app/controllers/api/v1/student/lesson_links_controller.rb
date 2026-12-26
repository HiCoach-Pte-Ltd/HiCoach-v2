module Api
  module V1
    module Student
      # A lesson, or a weekly lesson, the coach sent (spec, "A lesson the coach sends, 11 Dec 2026"): its page,
      # accepting (with the place picked first, where the student chooses it) and declining it, the same services
      # and sentences as hicoach.app's /l/CODE. The code is the one a "Waiting for you" card carries as its id.
      # What the app can't do yet (add a card, approve a hold with the bank) answers with web_url, hicoach.app's page.
      class LessonLinksController < StudentController
        before_action :find_link

        # GET /api/v1/student/lesson_links/:code
        def show = render(json: screen)

        # POST /api/v1/student/lesson_links/:code/decline {shown}: the screen's decline.shown, as it came. Sent again by the one who declined it (a double tap, or
        # an answer lost on a bad connection), it answers as the first time did; the coach isn't told again.
        def decline
          ::LessonLinks::Decline.new(@link, current_user, now: Time.current, shown: text_param(:shown)).call
          declined
        rescue ::Requests::Refused => e
          page.state == :declined && page.declined_by_viewer? ? declined : refused(e)
        end

        # POST /api/v1/student/lesson_links/:code/place {ticket, session}: the place picked from the suggestions
        # (GET /api/v1/places), saved with the coach's distance charge before accepting. Answers the page.
        def place
          ::LessonLinks::ChoosePlace.new(@link, current_user, now: Time.current, ticket: params[:ticket], session: params[:session]).call
          render json: { lesson_link: screen }
        rescue ::Requests::Refused => e
          refused(e)
        end

        # POST /api/v1/student/lesson_links/:code/accept {learner_name, birth_year, location_name, location_detail,
        # shown_cents, shown}: the last two are the screen's accept.shown_cents and accept.shown, sent back as they came.
        # Sent again by the one it booked for (a double tap, or an answer lost), it answers as the first time did;
        # nothing more is held and the coach isn't told again. A link whose time was taken says that again too.
        def accept
          result = ::LessonLinks::Confirm.new(@link, current_user, now: Time.current, learner_name: text_param(:learner_name),
                                              birth_year: params[:birth_year], location_name: text_param(:location_name),
                                              location_detail: text_param(:location_detail), shown_cents: params[:shown_cents],
                                              shown_place: params[:shown_place], shown: text_param(:shown)).call
          current_user.update!(roles: current_user.roles | [ @link.for_child ? "parent" : "student" ]) if result.status == :confirmed
          answered
        rescue ::Requests::Refused => e
          %i[confirmed taken].include?(page.state) ? answered : refused(e)
        end

        private

        def find_link
          @link = LessonLink.find_by_code(params[:code].to_s)
          not_found("link_not_found") unless @link
        end

        def page = @page ||= ::LessonLinks::Page.new(@link.reload, current_user, now: Time.current)
        def screen = ::Student::App::LinkScreen.new(page).call
        def declined = render(json: { notice: page.declined_notice, lesson_link: screen })

        # The booked page's sentence, or why the time was taken meanwhile.
        def answered = render(json: { notice: page.state == :confirmed ? page.confirmed_line : page.intro, lesson_link: screen })

        # The card to add or change and the bank's approval carry hicoach.app's page for them as web_url, which comes back to this
        # link's; the app opens its own "Your card" and "Approve your payment" for them (piece A5).
        def refused(error)
          return_to = "/l/#{@link.display_code}"
          web_url = case error.code
          when "card_needed", "card_declined", "payment_owed" then WebAddress.url("account/card?#{{ return_to: return_to }.to_query}")
          when "card_needs_approval" then WebAddress.url("account/pay/#{@link.first_lesson.id}?#{{ return_to: return_to }.to_query}")
          end
          render json: { error: { code: error.code, message: error.message, web_url: web_url }.compact }, status: error.http_status
        end
      end
    end
  end
end
