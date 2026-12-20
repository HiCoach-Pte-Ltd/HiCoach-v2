module Web
  # The signed-in person's own details on the student pages. Today that is their WhatsApp number,
  # asked for once right after they first sign in (spec, "Chat, 8 Dec 2026").
  class AccountsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    # POST /account/whatsapp_number {whatsapp_number, return_to}
    def whatsapp_number
      back = safe_return_path(params[:return_to]) || "/"
      return redirect_to(back) unless current_user

      number = WhatsappNumber.normalize(params[:whatsapp_number])
      if number
        current_user.update!(whatsapp_number: number)
      else
        flash[:number_error] = WhatsappNumber::ASK
        flash[:number_typed] = params[:whatsapp_number].to_s.first(30)
      end
      redirect_to back
    end

    # POST /account/name {name, return_to}: asked of a login moved from v1 without a name.
    def name
      back = safe_return_path(params[:return_to]) || "/"
      return redirect_to(back) unless current_user

      name = User.given_name(params[:name])
      if name
        current_user.update!(name: name, name_needed: false)
      else
        flash[:name_error] = User::NAME_ASK
        flash[:name_typed] = params[:name].to_s.first(User::NAME_MAX)
      end
      redirect_to back
    end
  end
end
