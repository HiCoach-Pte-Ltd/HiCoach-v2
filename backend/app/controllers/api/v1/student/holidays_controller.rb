module Api
  module V1
    module Student
      # "Holidays" in the app (piece A9, 3; spec, "Student holidays"): the services and sentences of
      # hicoach.app/account/holidays (Web::HolidaysController). A login sets, changes and removes holidays
      # for itself and its own children only (StudentHolidays.people); any other child or holiday is "not
      # found". Each change answers with hicoach.app's notice and the whole screen again. Dates are
      # "YYYY-MM-DD", whole Singapore days.
      class HolidaysController < StudentController
        include HolidayDates

        before_action :find_holiday, only: %i[change_preview update destroy]
        rescue_from(::Requests::Refused) { |e| render_error e.http_status, e.code, e.message }
        # The holiday, or the child, was removed by another request after it was found here.
        rescue_from(ActiveRecord::RecordNotFound) { |e| e.model == "Learner" ? child_not_found : holiday_not_found }

        # GET /api/v1/student/holidays
        def index
          render json: screen.call
        end

        # GET /api/v1/student/holidays/preview {starts_on, ends_on, learner_ids[]}: what setting it would
        # change. Changes nothing.
        def preview
          return unless (learners = find_learners)

          now = Time.current
          plan = ::StudentHolidays::Plan.new(current_user, learners: learners, **dates, now: now)
          plan.validate!
          render json: ::Student::App::HolidaysScreen.review(::Student::HolidayReview.new(plan, current_user, now: now))
        end

        # POST /api/v1/student/holidays {starts_on, ends_on, learner_ids[], shown}: shown is the preview's
        def create
          return unless (learners = find_learners)

          set = ::StudentHolidays::Set.new(current_user, learners: learners, **dates, now: Time.current, shown: text_param(:shown))
          again = nil
          once(done: -> { again = sent_again.holiday(learners, **dates, now: Time.current) }) { set.call }
          answer(::Student::HolidaysPage.set_notice(again || set.plan), :created)
        end

        # GET /api/v1/student/holidays/:id/change_preview: removing it, or, with starts_on and ends_on,
        # changing its dates. Changes nothing.
        def change_preview
          now = Time.current
          change = ::StudentHolidays::Change.new(@holiday, by: current_user, now: now, dates: dates_if_sent.values.presence).preview
          render json: ::Student::App::HolidaysScreen.change_review(::Student::HolidayChangeReview.new(change, current_user, now: now), @holiday)
        end

        # PATCH /api/v1/student/holidays/:id {starts_on, ends_on}
        def update = make_change(dates.values)

        # DELETE /api/v1/student/holidays/:id
        def destroy = make_change(nil)

        private

        def make_change(new_dates)
          change = ::StudentHolidays::Change.new(@holiday, by: current_user, now: Time.current, dates: new_dates,
                                                                seen: seen_dates, shown: text_param(:shown)).call
          answer(::Student::HolidaysPage.changed_notice(change))
        end

        # Both days, also when one is empty or not sent: the refusal then says what to pick, as hicoach.app's
        # form does.
        def dates = { starts_on: parse_date(params[:starts_on]), ends_on: parse_date(params[:ends_on]) }

        # Who is away, or a 404 when an id is not the login's or one of its children. An empty list in the
        # address ("learner_ids[]=") is nobody.
        def find_learners
          ids = Array(params[:learner_ids]).map(&:to_s).compact_blank
          return ::StudentHolidays.away(current_user, ids) if (ids - ::StudentHolidays.people(current_user).map(&:id)).empty?

          child_not_found
          nil
        end

        def child_not_found = render_error(:not_found, "not_found", Copy.refusal("child_not_found"))

        # A holiday of the login's or a child's, also one a coach set; anyone else's is a 404.
        def find_holiday
          @holiday = ::StudentHolidays.find(current_user, params[:id])
          holiday_not_found unless @holiday
        end

        def holiday_not_found = render_error(:not_found, "not_found", Copy.refusal("holiday_gone"))

        def screen = ::Student::App::HolidaysScreen.new(current_user, now: Time.current)

        def answer(notice, status = :ok)
          render json: { notice: notice, screen: screen.call }, status: status
        end
      end
    end
  end
end
