module Admin
  # Lessons in the admin panel (Joshua, 9 Dec 2026): find a coach's or student's lessons and group
  # classes, and see each one's history with its times (Admin::LessonTimeline). Read only.
  class LessonsController < BaseController
    SHOWN = 50

    # GET /lessons?q=: the latest lessons and classes made whose coach or student matches.
    def index
      @query = params[:q].to_s.strip
      return @lessons = @classes = [] if @query.empty?

      like = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"
      coaches = CoachProfile.joins(:user).where("users.name ILIKE :q OR users.email ILIKE :q", q: like).select(:id)
      people = User.where("name ILIKE :q OR email ILIKE :q", q: like).select(:id)
      learners = Learner.where("name ILIKE :q", q: like).select(:id)
      @lessons = Lesson.where(coach_profile_id: coaches).or(Lesson.where(payer_id: people)).or(Lesson.where(learner_id: learners))
                       .includes(:learner, coach_profile: :user).order(created_at: :desc).limit(SHOWN)
      @classes = GroupClass.where(coach_profile_id: coaches).includes(coach_profile: :user).order(created_at: :desc).limit(SHOWN)
    end

    # GET /lessons/:id
    def show
      @lesson = Lesson.includes(:learner, :payer, :unpaid_charge, :credit_refund, :cancellation, :weather_report,
                                { card_payments: :card_refunds }, coach_profile: :user).find(params[:id])
      @money = LessonMoney.new(@lesson).lines
      @rows = LessonTimeline.new(@lesson).rows
      @reports = LessonReports.new(@lesson).rows
      @changes = LessonChange.where(lesson: @lesson).includes(:staff).order(created_at: :desc)
    end
  end
end
