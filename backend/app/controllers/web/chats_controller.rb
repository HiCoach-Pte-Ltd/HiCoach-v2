module Web
  # The student's side of a chat with a coach, hicoach.app/chat/daniel-reyes (spec, "Chat, 8 Dec
  # 2026"): one page for each coach, opened by "Message Daniel" on a lesson link and on the booking
  # page. Anyone signed in can write to the coach there, so they can ask a question before booking;
  # the chat itself is made by their first message, and a coach's list holds no empty chats.
  class ChatsController < BaseController
    # The open page asks for its messages again whenever something changes, so that gets more room
    # than the pages people type an address or a message into.
    LIVE_REQUESTS_A_MINUTE = 120

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down },
               only: %i[show create report block unblock]
    rate_limit to: LIVE_REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip },
               with: -> { head :too_many_requests }, only: %i[messages live_ticket], name: "live"

    before_action :find_coach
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

    # POST /chat/:slug/messages {text}
    def create
      ApplicationRecord.transaction do
        conversation = @coach.conversations.find_by(person: current_user) ||
                       @coach.conversations.create_or_find_by!(person: current_user)
        ::Chat::Post.new(conversation, sender: current_user, as: "student", text: params[:text]).call
      end
      redirect_to page_path
    rescue Requests::Refused => e
      # Nothing was made. The page comes back with what was typed.
      @chat = view
      @error = e.message
      @typed = params[:text].to_s
      render :show, status: :unprocessable_entity
    end

    # POST /chat/:slug/report {reason}: sends the chat to HiCoach. The coach isn't told.
    def report
      conversation = find_conversation
      return redirect_to(page_path) unless conversation

      reason = params[:reason].to_s.strip
      if reason.present? && reason.length <= ChatReport::REASON_MAX
        conversation.reports.create!(reporter: current_user, reported_by: "student", reason: reason)
        flash[:chat_notice] = "Sent to HiCoach. We'll look at this chat."
      else
        flash[:chat_error] = Copy.refusal("report_reason")
      end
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
    # before any forwarding, signed in or not.
    def find_coach
      @coach = CoachProfile.find_by(slug: params[:slug])
      old = CoachProfileOldSlug.find_by(slug: params[:slug])&.coach_profile unless @coach
      return not_found unless [ @coach, old ].compact.any? { ::Identity::Access.bookable?(_1) }

      redirect_to("/chat/#{old.slug}", status: :moved_permanently) unless @coach
    end

    # Signed in, and not the coach themself (a coach answers in the coach app).
    def person? = current_user.present? && current_user.id != @coach.user_id
    helper_method :person?

    # They can use the chat once their WhatsApp number is given (it is part of signing up).
    def writer? = person? && current_user.whatsapp_number.present?

    def find_conversation = @coach.conversations.find_by(person: current_user)

    def view(before: nil) = ::Chat::StudentView.new(@coach, current_user, before: before, now: Time.current)

    def page_path = "/chat/#{@coach.slug}"
    helper_method :page_path
  end
end
