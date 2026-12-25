module Admin
  # Lessons in the admin panel (Joshua, 9 Dec 2026): find a coach's or student's lessons and group
  # classes, and see each one's history with its times (Admin::LessonTimeline). Read only;
  # giving money back is Admin::LessonGiveBacksController.
  class LessonsController < BaseController
    SHOWN = 50

    include SearchedList

    # GET /lessons, searched by {q, day}: the lessons and classes whose coach or student (or who pays) matches, on that day in Singapore
    # (in time order) or, with no day, the latest made. A day alone lists everyone's.
    # GET /lessons?view=out_of_reach: those the line at the top of every page counts (Admin::OutOfReach).
    # GET /lessons?view=not_paid_in_old_app: the finished lessons the old app was never paid for, the latest first. The check
    # on the night of the move (Import::V1::Checks) gives this address.
    def index
      return list_out_of_reach if params[:view] == "out_of_reach"
      return list_not_paid_in_old_app if params[:view] == "not_paid_in_old_app"

      @query = params[:q].to_s.strip
      @day = day_typed
      return @lessons = @classes = [] if @query.empty? && @day.nil?

      @lessons = listed(@query.empty? ? Lesson.all : lessons_of(@query)).includes(:learner)
      @classes = listed(@query.empty? ? GroupClass.all : classes_of(@query))
    end

    # GET /lessons/:id
    def show
      @lesson = Lesson.includes(:learner, :payer, :unpaid_charge, :credit_refund, :cancellation, :weather_report,
                                { card_payments: [ :card_refunds, :card_disputes ] }, coach_profile: :user).find(params[:id])
      @money = LessonMoney.new(@lesson).lines
      @rows = LessonTimeline.new(@lesson).rows
      @reports = LessonReports.new(@lesson).rows
      @changes = LessonChange.where(lesson: @lesson).includes(:staff).order(created_at: :desc)
      @now = Time.current
      @approver = StaffMember.approves_payouts?(current_staff)
    end

    private

    def list_out_of_reach
      @only_out_of_reach = true
      @lessons = out_of_reach.lessons.includes(:learner, coach_profile: :user)
      @classes = out_of_reach.classes.includes(coach_profile: :user)
    end

    def list_not_paid_in_old_app
      @lessons = in_pages(Lesson.not_paid_in_old_app.includes(:payer, coach_profile: :user).order(starts_at: :desc, id: :desc))
      render :not_paid_in_old_app
    end

    def day_typed
      Date.iso8601(params[:day].to_s)
    rescue ArgumentError
      nil
    end

    def coaches(query) = CoachProfile.where(user_id: People.search(query).select(:id)).select(:id)

    def lessons_of(query) = Lesson.where(coach_profile_id: coaches(query)).or(theirs(Lesson, query))

    # A student's classes are those they have or had a place in, or waited for.
    def classes_of(query)
      GroupClass.where(coach_profile_id: coaches(query))
                .or(GroupClass.where(id: theirs(GroupClassPlace, query).select(:group_class_id)))
                .or(GroupClass.where(id: theirs(GroupClassWait, query).select(:group_class_id)))
    end

    # The lessons, places or waits of the students found, or paid for by the people found.
    def theirs(model, query)
      learners = Learner.where("name ILIKE ?", "%#{Learner.sanitize_sql_like(query)}%").select(:id)
      model.where(payer_id: People.search(query).select(:id)).or(model.where(learner_id: learners))
    end

    def listed(found)
      found = @day ? found.where(starts_at: @day.in_time_zone.all_day).order(:starts_at) : found.order(created_at: :desc)
      found.includes(coach_profile: :user).limit(SHOWN)
    end
  end
end
