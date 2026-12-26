module Api
  module V1
    module Student
      # A package the coach sent (spec, "Payment links" and "Lesson packages"): its page and buying it with the saved
      # card, the same service and sentences as hicoach.app's /p/CODE (Web::PackageLinksController). Only a login the
      # link is for may read it, as on hicoach.app: anyone else, the coach and a second parent of the child it was sent
      # for get "not found", in the words of hicoach.app's page ("This link is for another account. ...") and nothing of the package.
      # Adding a card and paying what is owed carry web_url, the card page, which opens as the app's "Your card".
      # When the bank wants to approve the payment, Airwallex's own screen in the app does it (setup, then pay), as
      # the form on hicoach.app's page does: this server never receives a card number.
      class PackageLinksController < StudentController
        # Each try opens a payment with Airwallex, so it is limited as tightly as hicoach.app's.
        rate_limit to: ::Web::PackageLinksController::TRIES_A_MINUTE, within: 1.minute, by: -> { current_user.id }, name: "package",
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache, only: :buy
        rate_limit to: ::Web::PackageLinksController::TRIES_A_MINUTE, within: 1.minute, by: -> { current_user.id }, name: "package_form",
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache,
                   only: %i[setup pay]

        # The service's refusals that the app's other screens know by these codes, as the lesson link and the class say them.
        CODES = { "package_card_needed" => "card_needed", "package_owed" => "payment_owed",
                  "package_needs_approval" => "card_needs_approval" }.freeze

        # Airwallex couldn't be asked just now.
        UNAVAILABLE = "card_hold_unavailable".freeze

        before_action :find_link
        rescue_from ::Payments::Unavailable do |e|
          Rails.logger.warn("Package screen: #{e.message}")
          render_error(:service_unavailable, UNAVAILABLE, Copy.refusal(UNAVAILABLE))
        end

        # GET /api/v1/student/package_links/:code?promo_code=: with a promo code typed, buy says what it takes off, or
        # why it can't be used, before anything is paid. Nothing is counted.
        def show = render(json: screen)

        # POST /api/v1/student/package_links/:code/buy {auto_renew, promo_code, shown_cents, shown, shown_card, have_minutes, latest_purchase}: as hicoach.app's Pay button,
        # "Renew automatically" checked unless auto_renew is false. shown_cents is the screen's buy.shown_cents, sent back
        # as it came: when the price is no longer that, nothing is charged (package_price_changed) and the app reads the
        # screen again. shown is buy.shown, the same for how long the credit lasts, and buy.shown_card for the card (shown_changed). A build that doesn't send it is charged the price as it is now, as before.
        # Sent again by the login that bought it (a double tap, or an answer lost),
        # it answers as the first time did: nothing more is held or taken. Two at once wait for each other (the service).
        def buy
          buying { purchase.call }
        end

        # With credit of the package left, or just bought, it is refused first (package_have_some), with the question to ask in another;
        # sent again with another's have_minutes and latest_purchase, it buys. Any other press sends latest_purchase as the
        # screen's buy has it.
        #
        # POST /api/v1/student/package_links/:code/setup {auto_renew, promo_code, shown_cents, shown, have_minutes, latest_purchase}: after buy was refused
        # because the bank wants to approve the payment, what Airwallex's screen needs to start. Everything as buy was
        # sent it. An earlier try is let go first, so the price is never asked for twice. With nothing for the bank to
        # approve (bought meanwhile, or a promo code takes the whole price) it answers as buy does.
        def setup
          buying do
            started = purchase.start
            render json: { session: ::Payments::AppSession.payment(started, amount_cents: started.fetch(:amount_cents)) } unless started[:done]
          end
        end

        # POST /api/v1/student/package_links/:code/pay {intent_id}: Airwallex's screen finished; ask Airwallex what
        # happened, take the money and give the credit. Sent twice, it answers the same.
        def pay
          buying { purchase.finish(params[:intent_id]) }
        end

        private

        # Does the block, then answers with the package bought, unless the block has answered.
        def buying
          yield
          bought unless performed?
        rescue ::Requests::Refused => e
          # Bought meanwhile through the bank's form on hicoach.app, or by Airwallex's own message: hers, so not a refusal.
          fresh_page.state == :bought ? bought : refused(e)
        end

        def purchase
          ::Packages::Buy.new(@link, current_user, now: Time.current, auto_renew: auto_renew?, promo_code: text_param(:promo_code),
                                                   shown_cents: params[:shown_cents], shown: text_param(:shown), shown_card: text_param(:shown_card), have_minutes: params[:have_minutes],
                                                   latest_purchase: params[:latest_purchase])
        end

        def find_link
          @link = PackageLink.find_by_code(params[:code].to_s)
          return not_found("link_not_found") unless @link
          return if ::Student::App::PackageLinkScreen.readable?(page, current_user) || paying?

          # Sent to, or bought by, somebody else: what hicoach.app's page says to anyone with the link.
          render_error(:not_found, "not_found", "#{page.title}. #{page.intro}")
        end

        # The bank approved a payment of theirs, and someone else has bought through the link meanwhile: pay must reach
        # the service, which lets the hold on their card go. By the package: another press may have moved the payment to
        # another link of theirs (Packages::Buy#here).
        def paying?
          action_name == "pay" && params[:intent_id].present? &&
            PackagePurchase.exists?(package: @link.package, payer: current_user, intent_id: params[:intent_id].to_s)
        end

        def page = @page ||= ::PackageLinks::Page.new(@link, current_user, now: Time.current, promo_code: text_param(:promo_code))
        def screen = ::Student::App::PackageLinkScreen.new(page).call

        # The bought page's sentence: "Daniel has been told. You now have 10 h of tennis credit. It expires on 11 Dec 2027."
        def bought = render(json: { notice: fresh_page.intro, package_link: screen })

        # The page as the link now is, after the service changed it.
        def fresh_page
          @link.reload
          @page = nil
          page
        end

        def auto_renew? = ActiveModel::Type::Boolean.new.cast(params.fetch(:auto_renew, true)) != false

        # The service's own sentence. A card to add or a lesson to pay for first carries hicoach.app's card page (the
        # app's "Your card"). The bank's approval carries approve, the app's own step (setup, then pay), and the link's
        # page there with its form open, for the app in a browser and for builds without the step.
        def refused(error)
          code = CODES.fetch(error.code, error.code)
          web_url = case code
          when "card_needed", "payment_owed" then WebAddress.url(page.card_page.delete_prefix("/"))
          when "card_needs_approval"
            kept = { approve: 1, auto_renew: auto_renew? ? 1 : 0, promo_code: text_param(:promo_code).presence,
                     have_minutes: params[:have_minutes].presence&.then { _1.to_s.to_i }, latest_purchase: text_param(:latest_purchase).presence }.compact
            WebAddress.url("p/#{@link.display_code}?#{kept.to_query}")
          end
          approve = ::Student::App::PackageLinkScreen.new(page).approve if code == "card_needs_approval"
          another = ::Student::App::PackageLinkScreen.new(page).another if code == ::Packages::Buy::HAVE_SOME
          render json: { error: { code: code, message: error.message, web_url: web_url, approve: approve, another: another }.compact }, status: error.http_status
        end
      end
    end
  end
end
