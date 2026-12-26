module Admin
  # The lists staff search: Chats, Coaches, Lessons and Students. What they type is a name, an email or a
  # WhatsApp number, so it is posted and kept in their session, never in the page's address, which stays in
  # the browser's history and the server's log (question P21). Each list keeps only its last search.
  module SearchedList
    extend ActiveSupport::Concern

    included { before_action :open_list, only: :index }

    # POST to the list's own address: {q, view, day}.
    def search
      keep_list
      flash[:searched] = true # the layout's script goes to what was found
      redirect_to url_for(action: :index, as_left: 1)
    end

    private

    # ?as_left=1 is the list as it was left, apart from what the address says (a tab). ?person=ID searches for
    # that person, as "Their lessons" does.
    def open_list
      params.reverse_merge!(session.dig(:admin_lists, controller_name).to_h) if params[:as_left]
      params[:q] = User.find_by(id: params[:person])&.email if params[:person]
      keep_list
    end

    def keep_list
      typed = params.permit(:view, :q, :day).to_h.compact_blank.transform_values { _1.to_s.first(100) }
      session[:admin_lists] = (session[:admin_lists] || {}).merge(controller_name => typed)
    end
  end
end
