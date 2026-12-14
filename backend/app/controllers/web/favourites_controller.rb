module Web
  # The heart on Find a coach's cards and on a booking page (spec, "Find a coach, 14 Dec 2026"; slice 11, piece
  # 7): adding the coach to the signed-in login's favourites (Favourites::Add), removing them
  # (Favourites::Remove), each back to the page the heart was on (return_to, with Find a coach's filters), at
  # the coach's card there. Signed out, the heart opens a sign-in that comes back to that page.
  #
  # A coach who isn't there, can't be booked or is switched off is "not found", except that removing one
  # always works.
  class FavouritesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_coach
    # A heart sent from a page loaded before signing out (or before a switched-off account's sign-in ended).
    before_action -> { redirect_to(sign_in_path, status: :see_other) unless current_user }, only: %i[create destroy]

    # GET /:slug/favourite?return_to=/explore: the heart pressed signed out. Signed in (Google and Apple reload
    # this page once done), straight back.
    def show
      return redirect_to(back_path) if current_user

      @back = back_path
    end

    # POST /:slug/favourite {return_to}
    def create
      ::Favourites::Add.call(user: current_user, coach: @coach)
      redirect_to back_path(at_card: true), status: :see_other
    rescue ::Favourites::Add::Gone
      not_found
    end

    # DELETE /:slug/favourite {return_to}
    def destroy
      ::Favourites::Remove.call(user: current_user, coach: @coach)
      redirect_to back_path(at_card: true), status: :see_other
    end

    private

    def find_coach
      @coach = CoachProfile.includes(:user).find_by(slug: params[:slug].to_s)
      not_found unless @coach && (action_name == "destroy" || ::Identity::Access.bookable?(@coach))
    end

    # The page the heart was on, or the coach's booking page. On Find a coach, at the coach's card in the list
    # (its id), so the page doesn't open at the top again.
    def back_path(at_card: false)
      back = safe_return_path(params[:return_to]) || "/#{@coach.slug}"
      at_card && back.match?(%r{\A/explore(\?|\z)}) ? "#{back}#coach-#{@coach.slug}" : back
    end

    def sign_in_path = "/#{@coach.slug}/favourite?#{{ return_to: back_path }.to_query}"
  end
end
