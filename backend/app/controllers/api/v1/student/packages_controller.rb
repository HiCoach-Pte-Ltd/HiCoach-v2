module Api
  module V1
    module Student
      # "Your packages" in the app: the credit and packages hicoach.app's home shows on each coach card, and turning a
      # package's auto-renew off and on through Packages::AutoRenew, as hicoach.app's home does
      # (Web::PackageRenewalsController). Only the student who bought a package can switch it; anyone else's is
      # "not found", a second parent's too, as on hicoach.app. Each switch answers with hicoach.app's notice and the
      # screen again; sent twice, it answers the same and changes nothing more.
      class PackagesController < StudentController
        before_action :find_purchase, except: :index

        # GET /api/v1/student/packages
        def index = render(json: screen)

        # POST /api/v1/student/packages/:id/auto_renew_off
        def off
          ::Packages::AutoRenew.off(@purchase)
          answer
        end

        # POST /api/v1/student/packages/:id/auto_renew_on {shown_cents, shown}: needs a package that can still renew and a
        # saved card. One that buys the next package at once needs the price its button was drawn with.
        # A card to add answers with web_url, hicoach.app's card page, which comes back to the home page.
        def on
          answer(buying_cents: ::Packages::AutoRenew.on(@purchase, current_user, now: Time.current, shown_cents: params[:shown_cents], shown: text_param(:shown)))
        rescue ::Requests::Refused => e
          web_url = ::Student::App::PackagesScreen.card_url if e.code == "card_needed"
          render json: { error: { code: e.code, message: e.message, web_url: web_url }.compact }, status: e.http_status
        end

        private

        def find_purchase
          @purchase = ::Packages::AutoRenew.find(current_user, params[:id])
          not_found("package_not_yours") unless @purchase
        end

        def screen = ::Student::App::PackagesScreen.new(current_user, now: Time.current).call
        # renewed: the notice says what a renewal took, which the package's line on the screen doesn't.
        def answer(buying_cents: nil)
          render json: { notice: ::Packages::AutoRenew.notice(@purchase, buying_cents: buying_cents),
                         renewed: ::Packages::AutoRenew.off_after_renewing?(@purchase), screen: screen }
        end
      end
    end
  end
end
