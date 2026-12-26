module Api
  module V1
    module Coach
      # The coach sets a holiday for one student, for lessons with this coach only (spec, "A coach's
      # holiday for one student", Joshua, 9 Dec 2026), after reviewing it; and changes or removes
      # one they set. Dates are "YYYY-MM-DD". waive: true waives the late charges.
      class StudentHolidaysController < CoachController
        include HolidayDates

        # Removed by another request after find_holiday: by the family, or on the coach's other device.
        rescue_from(ActiveRecord::RecordNotFound) { holiday_not_found }

        # GET /api/v1/coach/student_holidays: the holidays the coach set that haven't ended.
        def index
          now = Time.current
          render json: { holidays: ::StudentHolidays.set_by_coach(coach_profile, now: now).map { entry(_1, now) } }
        end

        # GET /api/v1/coach/student_holidays/preview?learner_id=…&starts_on=…&ends_on=…
        def preview
          return unless (learner = find_learner)

          now = Time.current
          plan = ::StudentHolidays::Plan.new(current_user, learners: [ learner ], **dates, now: now, coach: coach_profile)
          plan.validate!
          render json: ::Coach::StudentHolidayReview.new(plan, now: now)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/student_holidays {learner_id, starts_on, ends_on, waive}
        def create
          return unless (learner = find_learner)

          now = Time.current
          set = ::StudentHolidays::Set.new(current_user, learners: [ learner ], **dates, now: now, coach: coach_profile, waive: waive?,
                                                          shown: text_param(:shown))
          there = nil
          holiday, plan = once(done: -> { there = sent_again.student_holiday(learner, **dates, waive: waive?, now: now) }) do
            [ set.call.first, set.plan ]
          end || there
          render json: { holiday: entry(holiday, now), notice: ::Coach::StudentHolidayChangeReview.set_notice(plan) }, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # GET /api/v1/coach/student_holidays/:id/change_preview: removing the holiday, or, with
        # starts_on and ends_on, changing its dates. Changes nothing.
        def change_preview
          return unless (holiday = find_holiday)

          now = Time.current
          change = ::StudentHolidays::Change.new(holiday, by: current_user, now: now, dates: dates_if_sent.values.presence).preview
          render json: ::Coach::StudentHolidayChangeReview.new(change, now: now)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # PATCH /api/v1/coach/student_holidays/:id {starts_on, ends_on, waive}
        def update
          return unless (holiday = find_holiday)

          change(holiday, dates.values)
        end

        # DELETE /api/v1/coach/student_holidays/:id
        def destroy
          return unless (holiday = find_holiday)

          change(holiday, nil)
        end

        private

        def change(holiday, new_dates)
          now = Time.current
          done = ::StudentHolidays::Change.new(holiday, by: current_user, now: now, dates: new_dates, waive: waive?, seen: seen_dates,
                                                              shown: text_param(:shown)).call
          render json: { holiday: (entry(holiday, now) if StudentHoliday.exists?(holiday.id)),
                         notice: ::Coach::StudentHolidayChangeReview.changed_notice(done) }
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # One of the coach's students, or a 404.
        def find_learner
          learner = ::StudentHolidays.student_of(coach_profile, params.require(:learner_id))
          render_error(:not_found, "not_found", Copy.refusal("student_not_found")) unless learner
          learner
        end

        # A holiday this coach set, or a 404 (another coach's, the student's own, or none).
        def find_holiday
          holiday = ::StudentHolidays.find_for_coach(coach_profile, params[:id])
          holiday_not_found unless holiday
          holiday
        end

        def holiday_not_found = render_error(:not_found, "not_found", Copy.refusal("holiday_not_found"))

        def waive? = [ true, "true" ].include?(params[:waive])

        def entry(holiday, now)
          holiday.reload
          { id: holiday.id, learner_id: holiday.learner_id, learner_name: holiday.learner.name,
            starts_on: holiday.starts_on.iso8601, ends_on: holiday.ends_on.iso8601,
            dates: ::Student::HolidaysPage.dates(holiday.starts_on, holiday.ends_on),
            first_day_stays: holiday.starts_on < now.in_time_zone.to_date }
        end
      end
    end
  end
end
