module Admin
  # Staff changing an upcoming lesson's day and time, length or place (Admin::ChangeLesson).
  class LessonChangesController < BaseController
    helper_method :student_page

    # GET /lessons/:lesson_id/change/new
    def new = show_form

    # GET /lessons/:lesson_id/change: where a refused form stands, asked for again.
    def form_page
      flash.keep
      redirect_to new_admin_lesson_change_path(params[:lesson_id])
    end

    # POST /lessons/:lesson_id/change {date, time, minutes, scope, place_ticket, place_session, location_detail, reason, seen, known}
    def create
      ChangeLesson.call(lesson, by: current_staff, now: Time.current, reason: text_param(:reason), scope: params[:scope],
                                starts_at: new_start, minutes: params[:minutes].presence&.to_i,
                                place_ticket: params[:place_ticket], place_session: params[:place_session],
                                location_detail: text_param(:location_detail), seen: text_param(:seen), known: text_param(:known))
      redirect_to student_page || admin_lesson_path(lesson), notice: "The lesson is changed. #{told}"
    rescue Refused, ::Requests::Refused => e
      # The form comes back as it was typed: a time that is taken is one box to change, not five.
      flash.now[:alert] = e.message
      flash.now[:refused] = refused(e.try(:field))
      @known = e.try(:known)
      @found = nil
      show_form(status: :unprocessable_entity)
    end

    private

    def show_form(status: :ok)
      @lesson = lesson
      @changes = LessonChange.where(lesson: @lesson).includes(:staff).order(created_at: :desc)
      weekly = @lesson.recurring_series&.status == "active"
      @closing = ChangeLesson.closing(@lesson, scope: weekly ? "all_later" : "this_lesson").includes(:requested_by, :lesson, :reschedule_request_times).to_a
      @longer_line = ChangeLesson.longer_line(@lesson, now: Time.current)
      @seen = ChangeLesson.shown(@lesson)
      @date, @time, @minutes = boxes
      @place = Places::Ticket.read(params[:place_ticket])
      render :new, status: status
    end

    # What staff typed in the day, start and length; a box they left as it was says what the lesson is now.
    def boxes
      was = text_param(:seen).presence || @seen
      %i[date time minutes].zip(was.split, @seen.split).map do |box, before, now|
        typed = text_param(box).presence
        typed == before ? now : typed || now
      end
    end

    def lesson = @found ||= Lesson.includes(:learner, :sport, :payer, :recurring_series, coach_profile: :user).find(params[:lesson_id])

    # The day and time typed, in Singapore; nil when they are the lesson's own.
    def new_start
      typed = Time.zone.parse("#{params[:date]} #{params[:time]}") if params[:date].present? && params[:time].present?
      typed if typed && typed != lesson.starts_at
    rescue ArgumentError
      raise Refused.new("Pick a day and a time.", field: :date)
    end

    # The page of the student who pays, or nil when they have none: nobody pays yet, or a coach or someone on the
    # staff list does (Students.all).
    def student_page = (admin_student_path(lesson.payer, anchor: "upcoming") if Students.all.exists?(lesson.payer_id))

    def told = "#{lesson.coach_profile.user.name} and #{lesson.payer&.name || 'the student'} are told."
  end
end
