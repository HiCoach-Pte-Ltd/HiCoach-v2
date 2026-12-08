module Api
  module V1
    module Coach
      # The coach's chats (spec, "Chat, 8 Dec 2026").
      class ConversationsController < CoachController
        # GET /api/v1/coach/conversations?page=1: the Messages tab.
        def index
          render json: ::Coach::ConversationList.new(coach_profile, page: params[:page], now: Time.current).call
        end

        # GET /api/v1/coach/conversations/unread: the number on the Messages tab.
        def unread
          render json: unread_total
        end

        # GET /api/v1/coach/conversations/people?query=lisa: who the coach can start a chat with.
        def people
          render json: ::Coach::ChatPeople.new(coach_profile, query: params[:query]).call
        end

        # POST /api/v1/coach/conversations {person_id} or {lesson_id}: opens the chat with that person,
        # or with the one who pays for that lesson. 201 for a new chat, 200 for the one they already have.
        def create
          person = person_to_chat_with
          return chat_not_found unless person

          conversation = coach_profile.conversations.find_by(person: person)
          status = conversation ? :ok : :created
          conversation ||= coach_profile.conversations.create_or_find_by!(person: person)
          render json: view(conversation), status: status
        end

        # GET /api/v1/coach/conversations/:id?before=<message id>: the chat screen.
        def show
          conversation = find_conversation
          return chat_not_found unless conversation

          render json: view(conversation)
        end

        # POST /api/v1/coach/conversations/:id/read: the coach has the chat open and has read it.
        def read
          conversation = find_conversation
          return chat_not_found unless conversation

          conversation.update!(coach_read_at: Time.current)
          ::Chat::Live.read(conversation, by: "coach")
          render json: unread_total
        end

        private

        def find_conversation = coach_profile.conversations.find_by(id: params[:id])

        def view(conversation)
          ::Coach::ConversationView.new(coach_profile, conversation, before: params[:before], now: Time.current).call
        end

        def unread_total = { unread: ::Chat::Unread.total_for_coach(coach_profile) }

        def person_to_chat_with
          if params[:lesson_id].present?
            Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)&.payer
          else
            person = User.find_by(id: params.require(:person_id))
            person if person && ::Chat::People.new(coach_profile).include?(person)
          end
        end

        def chat_not_found
          render_error :not_found, "not_found", Copy.refusal("chat_not_found")
        end
      end
    end
  end
end
