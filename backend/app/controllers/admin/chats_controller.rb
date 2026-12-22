module Admin
  # Student–coach chats in the admin panel (spec, "Chat, 8 Dec 2026" and "Admin panel sign-in"):
  # the "not answering" list (with the lesson requests a coach hasn't answered), reported chats, every chat, and one chat to read. Opening a chat is
  # logged before its messages are shown.
  class ChatsController < BaseController
    LIST_SIZE = 100
    VIEWS = %w[not_answering reported dealt_with all].freeze

    # GET /chats?view=not_answering|reported|dealt_with|all&q=
    def index
      @view = VIEWS.include?(params[:view]) ? params[:view] : "not_answering"
      @query = params[:q].to_s.strip
      @now = Time.current
      @not_answering_count = Conversation.not_answered(@now).count + Lesson.request_not_answered(@now).count
      @reported_count = ChatReport.not_dealt_with.count

      case @view
      when "not_answering"
        @chats = with_people(Conversation.not_answered(@now)).order(:waiting_since).limit(LIST_SIZE)
        @requests = Lesson.request_not_answered(@now).includes(:payer, coach_profile: :user).order(:created_at).limit(LIST_SIZE)
      when "reported", "dealt_with"
        reports = @view == "reported" ? ChatReport.not_dealt_with.order(created_at: :desc) : ChatReport.dealt_with.order(dealt_with_at: :desc)
        @reports = reports.includes(:reporter, :dealt_with_by, conversation: [ :person, { coach_profile: :user } ]).limit(LIST_SIZE)
      else
        @chats = with_people(searched(Conversation.where.not(last_message_at: nil)))
                 .order(last_message_at: :desc).limit(LIST_SIZE)
      end
    end

    # GET /chats/:id
    def show
      @chat = Conversation.includes(:person, coach_profile: :user).find(params[:id])
      ChatOpening.create!(staff: current_staff, conversation: @chat, opened_at: Time.current)
      @messages = @chat.messages.includes(:sender).order(:created_at, :id)
      @reports = @chat.reports.includes(:reporter, :dealt_with_by).order(created_at: :desc)
      @coach = @chat.coach_profile.user
    end

    private

    def with_people(scope) = scope.includes(:person, coach_profile: :user)

    # Chats whose coach or student has the words in their name or email.
    def searched(scope)
      return scope if @query.empty?

      like = "%#{Conversation.sanitize_sql_like(@query)}%"
      people = User.where("name ILIKE :q OR email ILIKE :q", q: like).select(:id)
      scope.where(person_id: people).or(scope.where(coach_profile_id: CoachProfile.where(user_id: people).select(:id)))
    end
  end
end
