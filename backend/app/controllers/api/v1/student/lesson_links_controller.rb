module Api
  module V1
    module Student
      # A lesson, or a weekly lesson, the coach sent (spec, "A lesson the coach sends, 11 Dec 2026"): its page
      # and declining it, the same services and sentences as hicoach.app's /l/CODE. The code is the one a
      # "Waiting for you" card carries as its id. Accepting stays on hicoach.app (web_url) for now: it can need
      # a name, a place picked from search, a card or the bank's approval, which the app's next piece builds.
      class LessonLinksController < StudentController
        before_action :find_link

        # GET /api/v1/student/lesson_links/:code
        def show = render(json: screen)

        # POST /api/v1/student/lesson_links/:code/decline. Sent again by the one who declined it (a double tap, or
        # an answer lost on a bad connection), it answers as the first time did; the coach isn't told again.
        def decline
          ::LessonLinks::Decline.new(@link, current_user, now: Time.current).call
          declined
        rescue ::Requests::Refused => e
          page.state == :declined && page.declined_by_viewer? ? declined : refused(e)
        end

        private

        def find_link
          @link = LessonLink.find_by_code(params[:code].to_s)
          not_found unless @link
        end

        def page = @page ||= ::LessonLinks::Page.new(@link.reload, current_user, now: Time.current)
        def screen = ::Student::App::LinkScreen.new(page).call
        def declined = render(json: { notice: page.declined_notice, lesson_link: screen })

        def refused(error) = render_error(error.http_status, error.code, error.message)
      end
    end
  end
end
