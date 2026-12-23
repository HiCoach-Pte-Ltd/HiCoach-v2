module Admin
  # Students in the admin panel (spec, "Admin panel sign-in", students piece, decided by Joshua on
  # 9 Dec 2026): the list and one student's page (Admin::Students). Read only for now. Opening a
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
  end
end
