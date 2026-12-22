module Web
  # An "Add another parent" link, hicoach.app/parent/<code> (spec, "Parents and children",
  # 9 Dec 2026): the person a parent sent it to signs in and joins as a parent of the child. A code
  # that matches no link is "not found".
  class ParentLinksController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_invite
    before_action -> { ask_for_number(page_path) }

    # GET /parent/:code
    def show
      @page = ::Student::ParentLinkPage.new(@invite, current_user, now: Time.current)
    end

    # POST /parent/:code/join
    def join
      return redirect_to(page_path) unless current_user

      child = ::ParentLinks.accept(@invite, current_user, now: Time.current)
      flash[:notice] = ::Student::ParentLinkPage.joined_notice(child)
      redirect_to ::Student::ChildrenPage::PATH
    rescue Requests::Refused
      # The page says why the link can't be used.
      redirect_to page_path
    end

    private

    def find_invite
      @invite = ParentInvite.includes(:learner, :invited_by).find_by_code(params[:code])
      not_found(line: "Check it was copied in full, or ask the other parent to send it again.") unless @invite
    end

    def page_path = "/parent/#{@invite.display_code}"
  end
end
