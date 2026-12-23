module Api
  module V1
    module Coach
      # Finding a student for a lesson link, the Students tab and one student's page.
      class StudentsController < CoachController
        # POST /api/v1/coach/students/search {query}. GET /api/v1/coach/students is every student, or with
        # ?payer_id= one person's; older apps send ?query=lisa there. for_lesson=true: those a lesson can be sent to.
        def index
          render json: ::Coach::StudentSearch.new(coach_profile, query: params[:query], payer_id: params[:payer_id],
                                                                  for_lesson: params[:for_lesson].to_s == "true").call
        end

        # GET /api/v1/coach/students/overview: the Students tab, one row per student with their figures.
        def overview
          render json: ::Coach::StudentsOverview.new(coach_profile).call
        end

        # GET /api/v1/coach/students/:id (a learner id): one student's page. Not found unless the
        # learner is the coach's student.
        def show
          page = ::Coach::StudentPage.new(coach_profile, params[:id]).call
          return render_error(:not_found, "not_found", Copy.refusal("student_not_found")) unless page

          render json: page
        end

        # GET /api/v1/coach/students/:id/history?page=2: the next 20 of the student's finished lessons.
        def history
          return render_error(:not_found, "not_found", Copy.refusal("student_not_found")) unless coach_profile.coach_students.exists?(learner_id: params[:id])

          render json: ::Coach::StudentHistory.new(coach_profile, params[:id], page: params[:page]).call
        end
      end
    end
  end
end
