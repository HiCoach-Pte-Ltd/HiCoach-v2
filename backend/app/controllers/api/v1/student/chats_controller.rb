module Api
  module V1
    module Student
      # The person's chats with their coaches (piece A8; spec, "Chat, 8 Dec 2026"), with the services and words
      # of hicoach.app's chat page (Web::ChatsController). A chat is found by the coach's booking page address,
      # because it doesn't exist until the first message. An address that is nobody's, the login's own, and
      # a coach whose account is switched off are "not found"; an old address answers as the current one.
      class ChatsController < StudentController
        # The open chat screen asks again whenever the live connection signals, as hicoach.app's open page
        # does, so it gets that page's room.
        rate_limit to: ::Web::ChatsController::LIVE_REQUESTS_A_MINUTE, within: 1.minute, by: -> { current_user.id },
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache,
                   name: "live", if: :live_request?

        before_action :find_coach, except: %i[index unread]
        before_action :writer!, only: %i[create report block unblock]
        before_action :find_conversation, only: %i[report block unblock]
        rescue_from(::Requests::Refused) { |e| render_error e.http_status, e.code, e.message }

        # GET /api/v1/student/chats: the Messages tab.
        def index
          render json: ::Student::App::ChatList.new(current_user, now: Time.current).call
        end

        # GET /api/v1/student/chats/unread: the number on the Messages tab.
        def unread
          render json: unread_total
        end

        # GET /api/v1/student/chats/:slug?before=<message id>: the chat screen. The latest page reads the chat,
        # as hicoach.app's page does; a page of earlier messages doesn't.
        def show
          screen = ::Student::App::ChatScreen.new(@coach, current_user, before: params[:before], now: Time.current)
          conversation = screen.view.conversation
          ::Chat::Unread.read_by_person(conversation) if conversation && !screen.view.earlier_page?
          render json: screen.call
        end

        # POST /api/v1/student/chats/:slug/read: the chat is on screen and a new message has been read.
        def read
          conversation = @coach.conversations.find_by(person: current_user)
          ::Chat::Unread.read_by_person(conversation) if conversation
          render json: unread_total
        end

        # POST /api/v1/student/chats/:slug/messages {text}: the first message makes the chat.
        def create
          ::Chat::StudentChat.send!(@coach, current_user, text_param(:text), now: Time.current)
          render json: screen, status: :created
        end

        # POST /api/v1/student/chats/:slug/report {reason}: sends the chat to HiCoach. The coach isn't told.
        def report
          notice = ::Chat::Report.call(@conversation, reporter: current_user, side: "student", reason: text_param(:reason))
          render json: { notice: notice }, status: :created
        end

        # POST /api/v1/student/chats/:slug/block: the person blocks the coach in this chat.
        def block
          ::Chat::Blocks.block(@conversation, "student")
          render json: screen
        end

        # DELETE /api/v1/student/chats/:slug/block: they lift their own block.
        def unblock
          ::Chat::Blocks.unblock(@conversation, "student")
          render json: screen
        end

        private

        def live_request? = action_name.in?(%w[show read])

        def find_coach
          @coach = ::Chat::StudentChat.coach(params[:slug], reader: current_user)
          not_found unless @coach && ::Chat::StudentChat.person?(@coach, current_user)
        end

        # Writing, reporting and blocking wait for the WhatsApp number, as on hicoach.app, which asks for it.
        def writer!
          return if ::Chat::StudentChat.writer?(@coach, current_user)

          render json: { error: { code: "number_needed", message: Copy.refusal("number_needed"), web_url: web_url } }, status: :conflict
        end

        # Reporting and blocking need a chat to be about.
        def find_conversation
          @conversation = @coach.conversations.find_by(person: current_user)
          not_found unless @conversation
        end

        def screen = ::Student::App::ChatScreen.new(@coach, current_user, now: Time.current).call

        def unread_total = { unread: ::Chat::Unread.total_for_person(current_user) }

        def web_url = WebAddress.url("chat/#{@coach.slug}")

        def not_found = render_error(:not_found, "not_found", Copy.refusal("chat_not_found"))
      end
    end
  end
end
