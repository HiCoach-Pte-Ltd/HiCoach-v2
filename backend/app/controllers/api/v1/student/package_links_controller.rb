module Api
  module V1
    module Student
      # A package the coach sent (spec, "Payment links" and "Lesson packages"): its page and buying it with the saved
      # card, the same service and sentences as hicoach.app's /p/CODE (Web::PackageLinksController). Only a login the
      # link is for may read it, as on hicoach.app: anyone else, the coach and a second parent of the child it was sent
      # for get "not found" (hicoach.app shows them "This link is for another account" and nothing of the package).
      # Adding a card, paying what is owed and the bank's approval carry web_url: the card page opens as the app's
      # "Your card" (piece A5); a package's bank approval stays on hicoach.app.
      class PackageLinksController < StudentController
        # Each try opens a payment with Airwallex, so it is limited as tightly as hicoach.app's.
        rate_limit to: ::Web::PackageLinksController::TRIES_A_MINUTE, within: 1.minute, by: -> { current_user.id }, name: "package",
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache, only: :buy

        # The service's refusals that the app's other screens know by these codes, as the lesson link and the class say them.
        CODES = { "package_card_needed" => "card_needed", "package_owed" => "payment_owed",
                  "package_needs_approval" => "card_needs_approval" }.freeze

        before_action :find_link

        # GET /api/v1/student/package_links/:code?promo_code=: with a promo code typed, buy says what it takes off, or
        # why it can't be used, before anything is paid. Nothing is counted.
        def show = render(json: screen)

        # POST /api/v1/student/package_links/:code/buy {auto_renew, promo_code, shown_cents}: as hicoach.app's Pay button,
        # "Renew automatically" checked unless auto_renew is false. shown_cents is the screen's buy.shown_cents, sent back
        # as it came: when the price is no longer that, nothing is charged (package_price_changed) and the app reads the
        # screen again. A build that doesn't send it is charged the price as it is now, as before.
        # Sent again by the login that bought it (a double tap, or an answer lost),
        # it answers as the first time did: nothing more is held or taken. Two at once wait for each other (the service).
        def buy
          ::Packages::Buy.new(@link, current_user, now: Time.current, auto_renew: auto_renew?, promo_code: text_param(:promo_code),
                                                   shown_cents: params[:shown_cents]).call
          bought
        rescue ::Requests::Refused => e
          # Bought meanwhile through the bank's form on hicoach.app: hers, so not a refusal.
          fresh_page.state == :bought ? bought : refused(e)
        end

        private

        def find_link
          @link = PackageLink.find_by_code(params[:code].to_s)
          not_found unless @link && ::Student::App::PackageLinkScreen.readable?(page, current_user)
        end

        def page = @page ||= ::PackageLinks::Page.new(@link, current_user, now: Time.current, promo_code: text_param(:promo_code))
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

        # The service's own sentence. A card to add or a lesson to pay for first carries hicoach.app's card page (the
        # app's "Your card"), and the bank's approval the link's page there with its form open; each comes back to the link.
        def refused(error)
          code = CODES.fetch(error.code, error.code)
          web_url = case code
          when "card_needed", "payment_owed" then WebAddress.url(page.card_page.delete_prefix("/"))
          when "card_needs_approval"
            kept = { approve: 1, auto_renew: auto_renew? ? 1 : 0, promo_code: text_param(:promo_code).presence }.compact
            WebAddress.url("p/#{@link.display_code}?#{kept.to_query}")
          end
          render json: { error: { code: code, message: error.message, web_url: web_url }.compact }, status: error.http_status
        end
      end
    end
  end
end
