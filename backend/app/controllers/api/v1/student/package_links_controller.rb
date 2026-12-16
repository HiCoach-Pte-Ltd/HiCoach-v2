module Api
  module V1
    module Student
      # A package the coach sent (spec, "Payment links" and "Lesson packages"): its page and buying it with the saved
      # card, the same service and sentences as hicoach.app's /p/CODE (Web::PackageLinksController). Only a login the
      # link is for may read it, as on hicoach.app: anyone else, the coach and a second parent of the child it was sent
      # for get "not found" (hicoach.app shows them "This link is for another account" and nothing of the package).
      # Adding a card, paying what is owed and the bank's approval stay on hicoach.app: those refusals carry web_url.
      class PackageLinksController < StudentController
        # Each try opens a payment with Airwallex, so it is limited as tightly as hicoach.app's.
        rate_limit to: ::Web::PackageLinksController::TRIES_A_MINUTE, within: 1.minute, by: -> { current_user.id }, name: "package",
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache, only: :buy

        # The service's refusals that the app's other screens know by these codes, as the lesson link and the class say them.
        CODES = { "package_card_needed" => "card_needed", "package_owed" => "payment_owed",
                  "package_needs_approval" => "card_needs_approval" }.freeze

        before_action :find_link

        # GET /api/v1/student/package_links/:code
        def show = render(json: screen)

        # POST /api/v1/student/package_links/:code/buy {auto_renew}: as hicoach.app's Pay button, "Renew automatically"
        # checked unless auto_renew is false. Sent again by the login that bought it (a double tap, or an answer lost),
        # it answers as the first time did: nothing more is held or taken. Two at once wait for each other.
        def buy
          one_at_a_time { ::Packages::Buy.new(@link, current_user, now: Time.current, auto_renew: auto_renew?).call }
          bought
        rescue ::Requests::Refused => e
          fresh_page.state == :bought ? bought : refused(e)
        end

        private

        def find_link
          @link = PackageLink.find_by_code(params[:code].to_s)
          not_found unless @link && ::Student::App::PackageLinkScreen.readable?(page, current_user)
        end

        def page = @page ||= ::PackageLinks::Page.new(@link, current_user, now: Time.current)
        def screen = ::Student::App::PackageLinkScreen.new(page).call

        # The bought page's sentence: "Daniel has been told. You now have 10 h of tennis credit, expires 11 Dec 2027."
        def bought = render(json: { notice: fresh_page.intro, package_link: screen })

        # The page as the link now is, after the service changed it.
        def fresh_page
          @link.reload
          @page = nil
          page
        end

        def auto_renew? = ActiveModel::Type::Boolean.new.cast(params.fetch(:auto_renew, true)) != false

        # One buy of a link at a time, across requests: the second waits, then finds it bought. A lock for the
        # connection's session, not a transaction, so what the service saves along the way stays saved. The link is
        # read again once the lock is had: the one read before it may have been bought meanwhile.
        def one_at_a_time
          key = [ "package_link:#{@link.id}" ]
          connection = ActiveRecord::Base.connection
          connection.exec_query("SELECT 1 FROM pg_advisory_lock(#{CoachLock::KEY_SQL})", "PackageLinkLock", key)
          @link.reload
          yield
        ensure
          connection&.exec_query("SELECT pg_advisory_unlock(#{CoachLock::KEY_SQL})", "PackageLinkLock", key)
        end

        # The service's own sentence. A card to add or a lesson to pay for first is on hicoach.app's card page, and the
        # bank's approval on the link's page there with its form open, until the app has them; each comes back to the link.
        def refused(error)
          code = CODES.fetch(error.code, error.code)
          web_url = case code
          when "card_needed", "payment_owed" then WebAddress.url(page.card_page.delete_prefix("/"))
          when "card_needs_approval"
            WebAddress.url("p/#{@link.display_code}?#{{ approve: 1, auto_renew: auto_renew? ? 1 : 0 }.to_query}")
          end
          render json: { error: { code: code, message: error.message, web_url: web_url }.compact }, status: error.http_status
        end
      end
    end
  end
end
