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
          if own_chat?
            return render_error(:unprocessable_entity, "chat_with_yourself", Copy.refusal("chat_with_yourself"))
          end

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

        # POST /api/v1/coach/conversations/:id/report {reason}: sends the chat to HiCoach.
        def report
          conversation = find_conversation
          return chat_not_found unless conversation

          reason = params[:reason].to_s.strip
          unless reason.present? && reason.length <= ChatReport::REASON_MAX
            return render_error(:unprocessable_entity, "invalid_report", Copy.refusal("report_reason"))
          end

          conversation.reports.create!(reporter: current_user, reported_by: "coach", reason: reason)
          render json: { reported: true }, status: :created
        end

        # POST /api/v1/coach/conversations/:id/block: the coach blocks the person in the chat. The
        # answer is the chat screen again.
        def block
          conversation = find_conversation
          return chat_not_found unless conversation

          ::Chat::Blocks.block(conversation, "coach")
          render json: view(conversation)
        end

        # DELETE /api/v1/coach/conversations/:id/block: the coach unblocks them.
        def unblock
          conversation = find_conversation
          return chat_not_found unless conversation

          ::Chat::Blocks.unblock(conversation, "coach")
          render json: view(conversation)
        end

        private

        def find_conversation = coach_profile.conversations.find_by(id: params[:id])

        def view(conversation)
          ::Coach::ConversationView.new(coach_profile, conversation, before: params[:before], now: Time.current).call
        end

        def unread_total = { unread: ::Chat::Unread.total_for_coach(coach_profile) }

        # Asked to chat with the coach themself: they booked a lesson with their own login, so they are
        # one of their own students.
        def own_chat?
          if params[:lesson_id].present?
            Lesson.where(id: params[:lesson_id], coach_profile: coach_profile, payer_id: current_user.id).exists?
          else
            params[:person_id].to_s == current_user.id
          end
        end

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
