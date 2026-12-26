module Api
  module V1
    module Coach
      # The coach's group classes (spec, "Group classes", answers of 8 Dec 2026): a class several
      # students join through one link.
      class GroupClassesController < CoachController
        before_action :find_group_class, except: %i[index defaults check create]

        rescue_from ::Requests::Refused do |e|
          render_error e.http_status, e.code, e.message
        end

        # GET /api/v1/coach/group_classes: the classes that haven't ended, soonest first.
        def index
          classes = coach_profile.group_classes.where(status: "open").where("ends_at > ?", Time.current).order(:starts_at, :id)
          render json: { group_classes: ::GroupClasses::Details.list(classes.to_a) }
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
          check = ::LessonLinks::Check.new(form, until_date: until_date, noun: "class").call.slice(:refusal, :warnings, :ends_on, :shown)
          render json: { **check, too_few_check: ::GroupClasses::Details.first_check(form, now: Time.current) }
        end

        # POST /api/v1/coach/group_classes {sport_id, starts_at, duration_minutes, repeats, ends_on, location_name,
        # capacity, min_students, rates, title, description, prerequisite, listed}
        def create
          group_class = ::GroupClasses::Create.new(coach_profile, params, now: Time.current).call
          render json: { group_class: ::GroupClasses::Details.call(group_class) }, status: :created
        end

        # GET /api/v1/coach/group_classes/:id
        def show
          LessonEvent.seen!(group_class, current_user)
          render json: { group_class: ::GroupClasses::Details.call(group_class) }
        end

        # PATCH /api/v1/coach/group_classes/:id {listed}: true when anyone can find the class, false when
        # only people with the link can; for a weekly class, every week. Answers the class as it is now.
        def update
          listed = params[:listed]
          raise ActionController::ParameterMissing.new(:listed) unless [ true, false ].include?(listed)
          raise ::Requests::Refused.new("class_started", Copy.refusal("class_started")) unless group_class.to_come?(Time.current)

          (group_class.group_class_series || group_class).update!(listed: listed)
          render json: { group_class: ::GroupClasses::Details.call(group_class) }
        end

        # PATCH /api/v1/coach/group_classes/:id/words {scope, title, description}: what the class is called and what it
        # covers, for "this_class" (the default) or "all_later" of a weekly class. Answers the class as it is now.
        def words
          edited = ::GroupClasses::EditWords.new(group_class, params, now: Time.current).call
          render json: { group_class: ::GroupClasses::Details.call(edited) }
        end

        # PATCH /api/v1/coach/group_classes/:id/terms {rates, location_name, place_id, location_detail, starts_on, changed}: a weekly
        # class's price and place from now on (GroupClasses::ChangeTerms). Answers the class as it is now.
        def terms
          changed = ::GroupClasses::ChangeTerms.new(group_class, params, now: Time.current).call
          render json: { group_class: ::GroupClasses::Details.call(changed) }
        end

        # GET /api/v1/coach/group_classes/:id/hiding: the coach's students, and which of them the class is
        # hidden from.
        def hiding
          render json: { students: ::GroupClasses::Hiding.new(group_class, now: Time.current).students }
        end

        # PUT /api/v1/coach/group_classes/:id/hiding {learner_ids: [], changed: []}: hides the class from these
        # students and nobody else, or only changes the students in changed. Answers the class as it is now.
        def hide
          ids = params[:learner_ids]
          raise ActionController::ParameterMissing.new(:learner_ids) unless ids.is_a?(Array)

          ::GroupClasses::Hiding.new(group_class, now: Time.current).save(ids, changed: params[:changed])
          render json: { group_class: ::GroupClasses::Details.call(group_class.reload) }
        end

        # POST /api/v1/coach/group_classes/:id/cancel {scope, reason, detail}: scope "this_class" (the
        # default), or "all_later" for a weekly class: this class and every later one. reason is one
        # the class's cancel_choices offer for that scope ("weather" or "other"; none for a class
        # nobody is in), and detail, optional, one of that reason's details. shown is the one that reason
        # came with. Answers the class as it is now, who was told, and the sentence that says so, with
        # any penalty point.
        def cancel
          asked = { scope: params[:scope], reason: text_param(:reason), detail: text_param(:detail), note: text_param(:note) }
          cancelled = nil
          result = once(done: -> { cancelled = sent_again.class_cancelled(group_class, **asked) }) do
            ::GroupClasses::Cancel.new(coach_profile, group_class, **asked, shown: text_param(:shown), now: Time.current).call
          end || cancelled
          render json: { group_class: ::GroupClasses::Details.call(result.group_class), told_names: result.told_names,
                         points: result.points, said: result.said }
        end

        # POST /api/v1/coach/group_classes/:id/late_cancels/:place_id {counts, shown}: whether a student who
        # cancelled late still counts towards the class size. counts is true or false. shown is the
        # question's own. Answers the class as it is now.
        def late_cancel
          counts = params[:counts]
          raise ActionController::ParameterMissing.new(:counts) unless [ true, false ].include?(counts)

          once(done: -> { sent_again.late_cancel?(group_class, params[:place_id], counts: counts) }) do
            ::GroupClasses::AnswerLateCancel.new(group_class, params[:place_id], counts: counts, now: Time.current,
                                                                                   shown: text_param(:shown)).call
          end
          render json: { group_class: ::GroupClasses::Details.call(group_class.reload) }
        end

        # POST /api/v1/coach/group_classes/:id/no_show_reports/:place_id/agree: the coach wasn't there, so
        # nobody pays for the class. Answers the class as it is now.
        def agree_no_show = answer_no_show(true)

        # POST /api/v1/coach/group_classes/:id/no_show_reports/:place_id/decline: the class went ahead.
        def decline_no_show = answer_no_show(false)

        # POST /api/v1/coach/group_classes/:id/student_weather/:place_id/agree: a student's weather report is right. It
        # counts for everybody in the class. Answers the class as it is now.
        def agree_weather = answer_weather(true)

        # POST /api/v1/coach/group_classes/:id/student_weather/:place_id/decline: the class goes on, or went on.
        def decline_weather = answer_weather(false)

        # GET /api/v1/coach/group_classes/:id/weather_options: the "Report weather" sheet.
        def weather_options
          render json: ::GroupClasses::WeatherStop.new(group_class, now: Time.current).options
        end

        # POST /api/v1/coach/group_classes/:id/weather_report {stopped_at}: weather stopped the class
        # at one of the times the sheet offers. Answers the class as it is now.
        def weather_report
          stopped_at = params.fetch(:stopped_at)
          stopped_at = (Time.zone.iso8601(stopped_at) rescue nil) if stopped_at.is_a?(String)
          once(done: -> { sent_again.class_weather?(group_class, stopped_at: stopped_at) }) do
            ::GroupClasses::WeatherStop.new(group_class, now: Time.current).report(stopped_at: stopped_at)
          end
          render json: { group_class: ::GroupClasses::Details.call(group_class.reload) }, status: :created
        end

        private

        attr_reader :group_class

        def answer_no_show(agree) = answer_report(::NoShows::Answer, :no_show_answer?, agree)
        def answer_weather(agree) = answer_report(::Weather::AnswerStudentReport, :weather_answer?, agree)

        def answer_report(service, done, agree)
          place = group_class.places.find_by(id: params[:place_id])
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless place

          once(done: -> { sent_again.public_send(done, place, agree: agree) }) do
            service.new(place, agree: agree, now: Time.current, by: current_user).call
          end
          render json: { group_class: ::GroupClasses::Details.call(group_class.reload) }
        end

        # Another coach's class, or an id that is no class, is not found.
        def find_group_class
          @group_class = coach_profile.group_classes.find_by(id: params[:id])
          render_error(:not_found, "not_found", Copy.refusal("group_class_not_found")) unless group_class
        end
      end
    end
  end
end
