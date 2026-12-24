module Web
  # The student's side of a chat with a coach, hicoach.app/chat/daniel-reyes (spec, "Chat, 8 Dec
  # 2026"): one page for each coach, opened by "Message Daniel" on a lesson link and on the booking
  # page. Anyone signed in can write to the coach there, so they can ask a question before booking;
  # the chat itself is made by their first message, and a coach's list holds no empty chats.
  class ChatsController < BaseController
    self.tab = :messages
    # The open page asks for its messages again whenever something changes, so that gets more room
    # than the pages people type an address or a message into.
    LIVE_REQUESTS_A_MINUTE = 120

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down },
               only: %i[show create report block unblock]
    rate_limit to: LIVE_REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor },
               with: -> { head :too_many_requests }, only: %i[messages live_ticket], name: "live"

    before_action :find_coach
    before_action :leave_session_cookie, only: %i[messages live_ticket]
    before_action -> { ask_for_number(page_path) }, only: %i[show create report block unblock]
    # Someone who can't write here (signed out, no number yet, the coach themself) goes back to the
    # page, which says why. The open page reloads itself when that happens to its own request.
    before_action -> { redirect_to page_path unless writer? }, only: %i[messages create report block unblock]
    before_action -> { head :forbidden unless writer? }, only: :live_ticket

    # GET /chat/:slug?before=<message id>
    def show
      return unless person?

      @chat = view(before: params[:before])
      ::Chat::Unread.read_by_person(@chat.conversation) if @chat.conversation && !@chat.earlier_page?
    end

    # GET /chat/:slug/messages: the latest messages alone, for the open page to swap in.
    def messages
      chat = view
      ::Chat::Unread.read_by_person(chat.conversation) if chat.conversation
      render partial: "web/chats/messages", locals: { chat: chat }
    end

    # POST /chat/:slug/messages {text, press}
    def create
      ::Chat::StudentChat.send!(@coach, current_user, text_param(:text), id: text_param(:press))
      redirect_to page_path
    rescue Requests::Refused => e
      # Nothing was made. The page comes back with what was typed.
      @chat = view
      @error = e.message
      @typed = text_param(:text).to_s
      render :show, status: :unprocessable_entity
    end

    # POST /chat/:slug/report {reason}: sends the chat to HiCoach. The coach isn't told.
    def report
      conversation = find_conversation
      return redirect_to(page_path) unless conversation

      flash[:chat_notice] = ::Chat::Report.call(conversation, reporter: current_user, side: "student", reason: text_param(:reason))
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:chat_error] = e.message
      redirect_to page_path
    end

    # POST /chat/:slug/block: the person blocks the coach in this chat.
    def block
      conversation = find_conversation
      ::Chat::Blocks.block(conversation, "student") if conversation
      redirect_to page_path
    end

    # DELETE /chat/:slug/block: they lift their own block.
    def unblock
      conversation = find_conversation
      ::Chat::Blocks.unblock(conversation, "student") if conversation
      redirect_to page_path
    end

    # POST /chat/:slug/live_ticket: what the open page connects to /cable with, to hear of a new
    # message at once (Chat::Live). 404 until there is a chat to listen to.
    def live_ticket
      conversation = find_conversation
      return head(:not_found) unless conversation

      render json: { ticket: ::Chat::Live.ticket_for(current_user), id: conversation.id }
    end

    private

    # The coach by their booking page address; one they used before forwards to the current one.
    # A coach whose account is switched off is not found, as on their booking page: by any address,
    # before any forwarding, signed in or not (Chat::StudentChat.coach).
    def find_coach
      @coach = ::Chat::StudentChat.coach(params[:slug], reader: current_user)
      return no_coach_here unless @coach

      redirect_to("/chat/#{@coach.slug}", status: :moved_permanently) if @coach.slug != params[:slug]
    end

    def person? = ::Chat::StudentChat.person?(@coach, current_user)
    helper_method :person?

    def writer? = ::Chat::StudentChat.writer?(@coach, current_user)

    def find_conversation = @coach.conversations.find_by(person: current_user)

    def view(before: nil) = ::Chat::StudentView.new(@coach, current_user, before: before, now: Time.current)

    def page_path = "/chat/#{@coach.slug}"
    helper_method :page_path
  end
end
