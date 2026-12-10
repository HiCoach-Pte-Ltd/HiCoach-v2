module Api
  module V1
    module Coach
      # The coach's group classes (spec, "Group classes", answers of 8 Dec 2026): a class several
      # students join through one link.
      class GroupClassesController < CoachController
        rescue_from ::Requests::Refused do |e|
          render_error e.http_status, e.code, e.message
        end

        # GET /api/v1/coach/group_classes: the classes that haven't ended, soonest first.
        def index
          classes = coach_profile.group_classes.where(status: "open").where("ends_at > ?", Time.current)
                                 .includes(:sport, :group_class_series, coach_profile: :user).order(:starts_at)
          render json: { group_classes: classes.map { ::GroupClasses::Details.call(_1) } }
        end

        # GET /api/v1/coach/group_classes/defaults?sport_id=...: what a new class starts with.
        def defaults
          render json: ::GroupClasses::Defaults.call(coach_profile, params)
        end

        # GET /api/v1/coach/group_classes/check?starts_at=...&duration_minutes=90&sport_id=...&repeats=true&ends_on=...
        def check
          ::GoogleCalendar::BusyNow.read(current_user, now: Time.current)
          form = ::GroupClasses::Form.time(coach_profile, params, now: Time.current)
          until_date = ::GroupClasses::Form.ends_on(params, form)
          render json: ::LessonLinks::Check.new(form, until_date: until_date, noun: "class").call.slice(:refusal, :warnings, :ends_on)
        end

        # POST /api/v1/coach/group_classes {sport_id, starts_at, duration_minutes, repeats, ends_on, location_name,
        # capacity, min_students, rates, title, description, prerequisite}
        def create
          group_class = ::GroupClasses::Create.new(coach_profile, params, now: Time.current).call
          render json: { group_class: ::GroupClasses::Details.call(group_class) }, status: :created
        end

        # GET /api/v1/coach/group_classes/:id. Another coach's class, or an id that is no class, is
        # not found.
        def show
          group_class = coach_profile.group_classes.find_by(id: params[:id])
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless group_class

          LessonEvent.seen!(group_class, current_user)
          render json: { group_class: ::GroupClasses::Details.call(group_class) }
        end

        # POST /api/v1/coach/group_classes/:id/cancel {scope, reason, detail}: scope "this_class" (the
        # default), or "all_later" for a weekly class: this class and every later one. reason is one
        # the class's cancel_choices offer for that scope ("weather" or "other"; none for a class
        # nobody is in), and detail, optional, one of that reason's details. Answers the class as it
        # is now, who was told, and the sentence that says so, with any penalty point.
        def cancel
          group_class = coach_profile.group_classes.find_by(id: params[:id])
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless group_class

          result = ::GroupClasses::Cancel.new(coach_profile, group_class, scope: params[:scope], reason: params[:reason],
                                                                           detail: params[:detail], note: params[:note],
                                                                           now: Time.current).call
          render json: { group_class: ::GroupClasses::Details.call(result.group_class), told_names: result.told_names,
                         points: result.points, said: result.said }
        end
      end
    end
  end
end
