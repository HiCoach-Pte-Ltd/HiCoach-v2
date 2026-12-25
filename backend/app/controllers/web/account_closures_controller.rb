module Web
  # "Close your account", hicoach.app/account/close (spec, "A student or parent who leaves", built
  # 22 Dec 2026): the page the app's screen is, with the same sentences (Identity::CloseAccount). It
  # says what closing does, what HiCoach keeps, and either what to finish first or the word to type.
  # Signed out, it says how to close an account, what goes and what stays, with the sign-in buttons: Google
  # Play publishes this address for people who no longer have the app.
  class AccountClosuresController < BaseController
    self.tab = :account
    PATH = "/account/close".freeze
    # The page here for the app's screen an outstanding thing's row opens (Item#address). The coach's screens
    # are only in the app, so a coach's row has none.
    PAGES = { "/my/home" => "/home", "/my/lessons" => "/lessons", "/my/account/card" => "/account/card" }.freeze
    # One lesson's: a request that keeps credit.
    def self.page_for(address) = PAGES[address] || address&.[](%r{\A/my(/lessons/[\w-]+)\z}, 1)&.then { "/home#{_1}" }

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action :sign_in_first, only: :create, unless: :current_user

    # GET /account/close
    def show
      return render(:signed_out) unless current_user

      @screen = closure(ends_credit: true).call
    end

    # POST /account/close {confirm, credit}: closes the account. Every sign-in has ended, this browser's too:
    # the person is at Home's sign-in buttons, which say the account is closed.
    def create
      notice = closure.close!(text_param(:confirm), credit: text_param(:credit)).fetch(:notice)
      sign_out
      flash[:notice] = notice
      redirect_to student_home_page_path, status: :see_other
    rescue Requests::Refused => e
      # The wrong word is said by its field; anything else (a booking arrived meanwhile) above the list.
      flash[e.code == "close_word" ? :close_word_error : :error] = e.message
      redirect_to PATH, status: :see_other
    end

    private

    # Closing pressed again after a lost answer is signed out by now: the page then says that the account is closed.
    def sign_in_first
      flash.keep(:sign_in_error)
      redirect_to PATH, status: :see_other
    end

    def closure(**more) = ::Identity::CloseAccount.new(current_user, now: Time.current, **more)
  end
end
