module Web
  # "Your children", hicoach.app/account/children (spec, "Parents and children", 9 Dec 2026): a
  # parent adds a child with a name and a birth year, changes them, and removes a child who has
  # never had a lesson or class booked. Signed out, the page shows the sign-in buttons; someone
  # else's child is "not found".
  class ChildrenController < BaseController
    PATH = ::Student::ChildrenPage::PATH

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(PATH) }
    before_action -> { redirect_to(PATH) unless current_user }, except: :index
    before_action :find_child, only: %i[update remove]

    # GET /account/children
    def index
      @page = ::Student::ChildrenPage.new(current_user, now: Time.current) if current_user
    end

    # POST /account/children {name, birth_year}
    def create
      child = ::Children.add(current_user, name: params[:name], birth_year: params[:birth_year], now: Time.current)
      flash[:notice] = ::Student::ChildrenPage.added_notice(child)
      redirect_to PATH
    rescue Requests::Refused => e
      flash[:add_error] = e.message
      flash[:add_name] = params[:name].to_s.first(::Children::NAME_MAX)
      flash[:add_year] = params[:birth_year].to_s.first(4)
      redirect_to PATH
    end

    # POST /account/children/:id {name, birth_year}
    def update
      ::Children.change(current_user, @child, name: params[:name], birth_year: params[:birth_year], now: Time.current)
      flash[:notice] = ::Student::ChildrenPage.changed_notice(@child)
      redirect_to PATH
    rescue Requests::Refused => e
      flash[:child_error] = e.message
      flash[:child_error_id] = @child.id
      redirect_to PATH
    end

    # POST /account/children/:id/remove
    def remove
      ::Children.remove(current_user, @child)
      flash[:notice] = ::Student::ChildrenPage.removed_notice(@child)
      redirect_to PATH
    rescue Requests::Refused => e
      flash[:child_error] = e.message
      flash[:child_error_id] = @child.id
      redirect_to PATH
    end

    private

    def find_child
      @child = ::Student::ChildrenPage.find(current_user, params[:id])
      not_found unless @child
    end
  end
end
