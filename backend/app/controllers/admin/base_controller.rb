module Admin
  # The admin panel for HiCoach staff, at admin.hicoach.app/admin (spec, "Admin panel sign-in").
  # Signed in with its own session cookie entry, separate from the student pages' sign-in. Every
  # page checks the staff list again, so someone removed is out at their next click, and so is a
  # staff member whose own account was switched off (Identity::Access), for good: switched on again,
  # they sign in afresh. Laid out for a computer;
  # kept out of search engines.
  class BaseController < ActionController::Base
    include TextParams
    layout "admin"

    # Sign-in attempts are slowed down: this many a minute from one connection.
    REQUESTS_A_MINUTE = 30

    # What someone else removed, merged or sent while this page was open.
    GONE = "Nothing was done: this isn't there to change any more. Someone may have dealt with it already.".freeze

    # A form of a page whose sign-in is gone (the browser was closed since, or somebody signed out in another tab).
    OUT_OF_DATE = "This page was out of date, so nothing was sent.".freeze

    rescue_from ActiveRecord::RecordNotFound, with: :gone
    rescue_from ActionController::InvalidAuthenticityToken, with: :out_of_date

    before_action :keep_private
    before_action :require_staff
    helper_method :current_staff, :google_client_id, :sg_time, :sg_day, :holds_warning, :out_of_reach, :list_as_left

    # The card holds check runs every 5 minutes; this late, staff are warned on every page.
    HOLDS_LATE_AFTER = 30.minutes

    private

    def keep_private
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
      response.headers["Referrer-Policy"] = "same-origin"
      response.headers["Cache-Control"] = "no-store"
    end

    def current_staff
      return @current_staff if defined?(@current_staff)

      user = session[:staff_user_id] && EndedWebSignIn.person(session[:staff_user_id], session)
      @current_staff = StaffMember.active_user?(user) && !::Identity::Access.refused?(user) && current_sign_in?(user) ? user : nil
    end

    def require_staff
      return if current_staff

      session.delete(:staff_user_id)
      return redirect_to(admin_sign_in_path) if request.get? || request.head?

      sign_in_again
    end

    # The page again, or the sign-in first; what was typed is put back once the form is there (admin/shared/_keep_typed).
    def out_of_date(error)
      raise error unless request.format.html?
      return sign_in_again unless current_staff

      redirect_back_or_to admin_root_path, allow_other_host: false, alert: "#{OUT_OF_DATE} Check it, then send it again."
    end

    # SessionsController opens the page they were on.
    def sign_in_again
      from = url_from(request.referer)
      session[:staff_back_to] = URI(from).request_uri if from
      redirect_to admin_sign_in_path, alert: "#{OUT_OF_DATE} Sign in, then send it again."
    end

    # Not a sign-in from before the account was switched off and on again: that one ended for good.
    def current_sign_in?(user) = session[:staff_access_stamp] == ::Identity::Access.stamp(user)

    def sign_in_staff(user)
      SecurityEvent.signed_in(user, way: "google", place: "admin")
      EndedWebSignIn.add(session)
      reset_session
      session[:staff_user_id] = user.id
      session[:staff_access_stamp] = ::Identity::Access.stamp(user)
      @current_staff = user
    end

    def sign_out_staff
      EndedWebSignIn.add(session)
      reset_session
      @current_staff = nil
    end

    # The Google web client id the sign-in button uses; the button is hidden while it isn't set.
    def google_client_id = ENV["GOOGLE_WEB_CLIENT_ID"].presence

    # Keeps who did something that no other record says (StaffAction). words: "Removed the photo".
    def keep_action(words, coach: nil) = StaffAction.create!(staff: current_staff, coach_profile: coach, words: words)

    # While payments are on and the card holds check hasn't finished a run for HOLDS_LATE_AFTER:
    # "Card holds last checked 2 h ago: lessons may go unheld." (decided by Joshua, 9 Dec 2026). A
    # lesson can end up unpaid only when that check isn't running. Nil otherwise.
    def holds_warning
      return unless Payments.on?

      last = JobRun.finished_at(CardHoldsJob::RUN_NAME)
      return "Card holds haven't been checked yet: lessons may go unheld." if last.nil?

      minutes = ((Time.current - last) / 60).floor
      return if minutes < HOLDS_LATE_AFTER.in_minutes

      ago = if minutes < 60 then "#{minutes} min"
      elsif minutes < 48 * 60 then "#{minutes / 60} h"
      else "#{minutes / (24 * 60)} days"
      end
      "Card holds last checked #{ago} ago: lessons may go unheld."
    end

    # What was cancelled lately because Airwallex couldn't be reached.
    def out_of_reach = @out_of_reach ||= OutOfReach.new(now: Time.current)

    # A button on a page that is out of date: back to that page, as it is now, saying so. An address that was
    # never on a page of the panel is still "not found".
    def gone(error)
      raise error if request.get? || request.head? || url_from(request.referer).nil?

      redirect_back_or_to admin_root_path, allow_other_host: false, alert: GONE
    end

    # What a refused form's redirect carries: why, and which box of which form to put right.
    def refusal(error, field: error.try(:field)) = { alert: error.message, flash: { refused: refused(field) } }

    # The form is named as the page's scripts name it: its address and Rails' _method.
    def refused(field) = { "field" => field, "form" => "#{request.path} #{params[:_method]}" }

    # A refused form on a list page: the page again with what was typed (its view reads params) and why.
    def show_again(message, field: nil)
      flash.now[:alert] = message
      flash.now[:refused] = refused(field)
      index
      render :index, status: :unprocessable_entity
    end

    # A list page keeps its tab, search and day for the "←" link on the pages opened from it.
    def keep_list
      typed = params.permit(:view, :q, :day).to_h.compact_blank.transform_values { _1.to_s.first(100) }
      session[:admin_lists] = (session[:admin_lists] || {}).merge(controller_name => typed)
    end

    # list_as_left("coaches") => { q: "daniel", view: "verified" }
    def list_as_left(list) = session.dig(:admin_lists, list).to_h.symbolize_keys

    # ?as_left=1 opens the list as it was left without what staff typed being in the address.
    def reopen_list = (params.merge!(list_as_left(controller_name)) if params[:as_left])

    # A list opened in full comes this many rows at a time: ?page=2 is the next ones (AdminListsHelper#page_links).
    # Its order must end in the id, so that no row is on two pages.
    ROWS_A_PAGE = 100

    def in_pages(list)
      last = [ (list.unscope(:includes, :order).count / ROWS_A_PAGE.to_f).ceil, 1 ].max
      list.limit(ROWS_A_PAGE).offset((text_param(:page).to_i.clamp(1, last) - 1) * ROWS_A_PAGE)
    end

    # "Tue 8 Dec, 3:05 pm" in Singapore time.
    def sg_time(time)
      time&.in_time_zone("Asia/Singapore")&.strftime("%a %-d %b %Y, %-l:%M %P")
    end

    # "Tue 8 Dec 2026" in Singapore time.
    def sg_day(time)
      time&.in_time_zone("Asia/Singapore")&.strftime("%a %-d %b %Y")
    end
  end
end
