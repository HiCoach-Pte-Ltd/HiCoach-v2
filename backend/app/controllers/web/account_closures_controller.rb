module Web
  # "Close your account", hicoach.app/account/close (spec, "A student or parent who leaves", built
  # 22 Dec 2026): the page the app's screen is, with the same sentences (Identity::CloseAccount). It
  # says what closing does, what HiCoach keeps, and either what to finish first or the word to type.
  # Signed out, it goes to Account, which shows the sign-in buttons.
  class AccountClosuresController < BaseController
    self.tab = :account
    PATH = "/account/close".freeze
    # The page here for the app's screen an outstanding thing's row opens (Item#address). The coach's screens
    # are only in the app, so a coach's row has none.
    PAGES = { "/my/home" => "/home", "/my/lessons" => "/lessons", "/my/account/card" => "/account/card" }.freeze
    # One lesson's: a request that keeps credit.
    def self.page_for(address) = PAGES[address] || address&.[](%r{\A/my(/lessons/[\w-]+)\z}, 1)&.then { "/home#{_1}" }

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { redirect_to(student_account_page_path) unless current_user }

    # GET /account/close
    def show
      @screen = closure.call
    end

    # POST /account/close {confirm}: closes the account. Every sign-in has ended, this browser's too:
    # the person is at Home's sign-in buttons, which say the account is closed.
    def create
      notice = closure.close!(text_param(:confirm)).fetch(:notice)
      sign_out
      flash[:notice] = notice
      redirect_to student_home_page_path, status: :see_other
    rescue Requests::Refused => e
      # The wrong word is said by its field; anything else (a booking arrived meanwhile) above the list.
      flash[e.code == "close_word" ? :close_word_error : :error] = e.message
      redirect_to PATH, status: :see_other
    end

    private

    def closure = ::Identity::CloseAccount.new(current_user, now: Time.current)
  end
end
