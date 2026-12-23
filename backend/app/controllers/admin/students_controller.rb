module Admin
  # Students in the admin panel (spec, "Admin panel sign-in", students piece, decided by Joshua on
  # 9 Dec 2026): the list and one student's page (Admin::Students). Opening a
  # student's page isn't logged; opening one of their chats is, as everywhere.
  class StudentsController < BaseController
    before_action :keep_list, only: :index

    # GET /students?view=all|credit|owes&q=
    def index
      @view = Students::VIEWS.include?(params[:view]) ? params[:view] : "all"
      @query = params[:q].to_s.strip
      today = Time.current.to_date
      @students = Students.list(view: @view, query: @query, today: today).load
      @rows = Students.rows(@students, today: today)
    end

    # GET /students/:id
    def show
      @page = Students::Page.new(Students.all.find(params[:id]), now: Time.current)
    end

    # DELETE /students/:id/parent_question: they are 18 or over, so the next sign-in asks for no parent
    # (Identity::ParentTakesOver).
    def parent_question
      user = Students.all.find(params[:id])
      if user.parent_needed
        user.update!(parent_needed: false)
        keep_action("Said that #{user.name} is 18 or over")
      end
      redirect_to admin_student_path(user, anchor: "parent"), notice: "#{user.name} isn't asked for a parent any more."
    end
  end
end
