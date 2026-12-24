module Web
  # Rating a coach, hicoach.app/home/reviews/<slug> (spec, "Find a coach, 14 Dec 2026"; slice 11,
  # piece 4): the form, or why it can't be written yet (Student::ReviewPage); saving it (Reviews::Write)
  # and deleting it (Reviews::Delete), each back to the page with a line saying what happened, or a
  # refused save shown again with the reason. Signed
  # out, it goes to Home, which shows the sign-in buttons, as a lesson's page does. A coach who isn't
  # there, or whose account is switched off, is "not found", except that a review of them can still be
  # deleted.
  class ReviewsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { go_sign_in unless current_user }
    before_action -> { ask_for_number(request.path) }
    before_action :find_coach

    # GET /home/reviews/:slug
    def show
      @page = ::Student::ReviewPage.new(current_user, @coach, now: Time.current)
    end

    # POST or PATCH /home/reviews/:slug {stars, words, anonymous, shown_stars, shown_words, shown_anonymous}: shown_* are
    # what the page opened with, so an older tab changes only what was changed on it (Reviews::Write).
    def save
      written = ::Reviews::Write.call(author: current_user, coach: @coach, stars: params[:stars], words: params[:words],
                                      anonymous: params[:anonymous], changed: changed, now: Time.current)
      flash[:notice] = ::Student::ReviewPage.saved_notice(written, @coach)
      redirect_to page_path, status: :see_other
    rescue Requests::Refused => e
      # The form again, with the reason and what was picked and typed (too long for the cookie a flash
      # line goes in).
      @page = ::Student::ReviewPage.new(current_user, @coach, now: Time.current)
      @error = e.message
      @stars = Integer(params[:stars].to_s, exception: false)
      @words = params[:words] if params[:words].is_a?(String)
      @anonymous = params[:anonymous] == "1"
      @shown = %w[stars words anonymous].index_with { params["shown_#{_1}"].to_s } if changed
      render :show, status: :unprocessable_entity
    end

    # DELETE /home/reviews/:slug
    def destroy
      ::Reviews::Delete.call(author: current_user, coach: @coach)
      flash[:notice] = ::Student::ReviewPage.deleted_notice(@coach)
      redirect_to(Identity::Access.bookable?(@coach) ? page_path : "/home", status: :see_other)
    end

    private

    def find_coach
      @coach = action_name == "destroy" ? CoachProfile.find_by(slug: params[:slug].to_s) : ::Student::ReviewPage.coach(params[:slug])
      no_coach_here unless @coach
    end

    # What was changed on the page; nil from a page opened before it said what it showed.
    def changed
      return unless params.key?(:shown_stars)

      %w[stars words anonymous].reject { |field| same?(params[field], params["shown_#{field}"]) }
    end

    # A browser sends each line break as two characters.
    def same?(typed, shown) = typed.to_s.gsub("\r\n", "\n") == shown.to_s.gsub("\r\n", "\n")

    def page_path = ::Student::ReviewPage.path(@coach)
  end
end
