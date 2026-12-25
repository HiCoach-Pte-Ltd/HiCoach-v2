module Web
  # A parent takes over the login of a student under 18 (Identity::ParentTakesOver). The question is on every page
  # (web/shared/parent_takes_over): first the parent's own email, which waits in the session cookie, then the code sent
  # to it with the rest. Each form goes back to the page it was on.
  class ParentTakeoversController < BaseController
    include EmailCodeLimits

    skip_before_action :ask_parent_first
    before_action :find_login
    limit_parent_codes

    # POST /account/parent/code {email, again, return_to}: again from "Send a new code", so the page says so.
    def create
      session[:parent_email] = ::Identity::ParentTakesOver.ask(current_user, text(:email))
      flash[:code_again] = true if params[:again]
      go_back
    rescue Requests::Refused => e
      refuse(e.message)
    end

    # DELETE /account/parent/code {return_to}: "Use another email".
    def destroy
      session.delete(:parent_email)
      go_back
    end

    # POST /account/parent {code, name, adult, password, return_to}. It ends every sign-in, this browser's too, so the
    # parent is at Home's sign-in buttons.
    def finish
      notice = ::Identity::ParentTakesOver.call(current_user, email: session[:parent_email].to_s, code: text(:code), name: params[:name],
                                                adult: params[:adult] == "1", password: text_param(:password), place: "web")
      return go_back unless notice

      sign_out
      flash[:notice] = notice
      redirect_to student_home_page_path, status: :see_other
    rescue Requests::Refused => e
      # The next one has to be another address.
      session.delete(:parent_email) if e.code == "email_taken"
      # The code is still good, unless it is what was wrong.
      flash[:code_typed] = text(:code).first(20) unless %w[email_taken invalid_code].include?(e.code)
      refuse(e.message)
    end

    private

    def find_login = (go_back unless current_user)

    def go_back = redirect_to(return_path_or_home, status: :see_other)

    def too_many_tries(message) = refuse(message)

    def refuse(message)
      flash[:parent_error] = message
      flash[:email_typed] = text(:email).first(254)
      flash[:name_typed] = params[:name].to_s.first(User::NAME_MAX)
      go_back
    end
  end
end
