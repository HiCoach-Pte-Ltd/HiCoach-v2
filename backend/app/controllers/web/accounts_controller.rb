module Web
  # The signed-in person's own details on the student pages: their WhatsApp number, asked for once right
  # after they first sign in (spec, "Chat, 8 Dec 2026") and changed later from Account, and their name.
  class AccountsController < BaseController
    self.tab = :account
    WHATSAPP_PATH = "/account/whatsapp".freeze
    NAME_PATH = "/account/name".freeze

    limit_open_pages
    skip_before_action :ask_parent_first, only: :parent

    # POST /account/whatsapp_number {whatsapp_number, return_to}
    def whatsapp_number
      back = return_path_or_home
      return redirect_to(back) unless current_user

      save_number
      redirect_to back
    end

    # GET /account/whatsapp: the same page with the number to change. Signed out, Account asks to sign in.
    def edit_whatsapp
      return redirect_to(student_account_page_path) unless current_user

      ask_for_number(WHATSAPP_PATH)
      render "web/shared/whatsapp_number", locals: { change: true } unless performed?
    end

    # POST /account/whatsapp {whatsapp_number}
    def update_whatsapp
      return redirect_to(student_account_page_path) unless current_user
      return redirect_to(WHATSAPP_PATH) unless save_number

      flash[:notice] = "WhatsApp number saved."
      redirect_to student_account_page_path
    end

    # GET /account/name: "Your name" with the name to change. Signed out, Account asks to sign in.
    def edit_name
      return redirect_to(student_account_page_path) unless current_user

      ask_for_number(NAME_PATH)
      render "web/shared/your_name", locals: { change: true } unless performed?
    end

    # POST /account/name {name, return_to}: asked of a login moved from v1 without a name. From Account, {name, change}.
    def name
      back = params[:change] ? NAME_PATH : return_path_or_home
      return redirect_to(back) unless current_user

      current_user.take_name!(params[:name])
      return redirect_to(back) unless params[:change]

      redirect_to student_account_page_path, notice: "Name saved."
    rescue Requests::Refused => e
      flash[:name_error] = e.message
      flash[:name_typed] = params[:name].to_s.first(User::NAME_MAX)
      redirect_to back
    end

    # POST /account/parent {name, adult, password, return_to}: a parent takes over the login of a student under 18
    # (Identity::ParentTakesOver). It ends every sign-in, this browser's too, so the parent is at Home's sign-in buttons.
    def parent
      back = return_path_or_home
      return redirect_to(back) unless current_user

      notice = ::Identity::ParentTakesOver.call(current_user, name: params[:name], adult: params[:adult] == "1", password: text_param(:password), place: "web")
      return redirect_to(back) unless notice

      sign_out
      flash[:notice] = notice
      redirect_to student_home_page_path, status: :see_other
    rescue Requests::Refused => e
      flash[:parent_error] = e.message
      flash[:name_typed] = params[:name].to_s.first(User::NAME_MAX)
      redirect_to back
    end

    private

    # Keeps the number typed, or says how to type one. True once kept.
    def save_number
      number = WhatsappNumber.normalize(params[:whatsapp_number])
      if number
        current_user.take_whatsapp_number!(number)
        return true
      end

      flash[:number_error] = WhatsappNumber::ASK
      flash[:number_typed] = params[:whatsapp_number].to_s.first(30)
      false
    end
  end
end
