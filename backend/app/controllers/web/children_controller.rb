module Web
  # "Your children", hicoach.app/account/children (spec, "Parents and children", 9 Dec 2026): a
  # parent adds a child with a name and a birth year, changes them, and removes a child who has
  # never had a lesson or class booked. "Add another parent" makes a link to send (ParentLinks), and a
  # parent who joined through it can be removed again. Signed out, the page shows the sign-in buttons; someone
  # else's child is "not found".
  class ChildrenController < BaseController
    self.tab = :account
    PATH = ::Student::ChildrenPage::PATH

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number(PATH) }
    before_action -> { redirect_to(PATH) unless current_user }, except: :index
    before_action :find_child, only: %i[update remove parent_link remove_parent]
    # Removed by another request after find_child.
    rescue_from(ActiveRecord::RecordNotFound) { child_gone }

    # GET /account/children
    def index
      @page = ::Student::ChildrenPage.new(current_user, now: Time.current) if current_user
    end

    # POST /account/children {name, birth_year}
    def create
      asked = { name: text_param(:name), birth_year: params[:birth_year], now: Time.current }
      again = nil
      child = once(done: -> { again = sent_again.child_added(**asked) }) { ::Children.add(current_user, **asked) }
      flash[:notice] = ::Student::ChildrenPage.added_notice(child || again)
      redirect_to PATH
    rescue Requests::Refused => e
      flash[:add_error] = e.message
      flash[:add_error_field] = ::Student::ChildrenPage.field(e.code)
      flash[:add_name] = text_param(:name).to_s.first(::Children::NAME_MAX)
      flash[:add_year] = params[:birth_year].to_s.first(4)
      # The form is under the list: back to it, or a phone shows only the top of the page.
      redirect_to "#{PATH}#add-child"
    end

    # POST /account/children/:id {name, birth_year, shown_name, shown_birth_year}
    def update
      ::Children.change(current_user, @child, name: typed(:name), birth_year: typed(:birth_year), now: Time.current,
                                               shown: { name: params[:shown_name], birth_year: params[:shown_birth_year] })
      flash[:notice] = ::Student::ChildrenPage.changed_notice(@child)
      redirect_to PATH
    rescue Requests::Refused => e
      refused(e, typed: true)
    end

    # POST /account/children/:id/remove
    def remove
      ::Children.remove(current_user, @child)
      flash[:notice] = ::Student::ChildrenPage.removed_notice(current_user, @child)
      redirect_to PATH
    rescue Requests::Refused => e
      refused(e)
    end

    # POST /account/children/:id/parent_link: "Add another parent" makes the link to send, which the
    # page then shows.
    def parent_link
      ::ParentLinks.create(current_user, @child, now: Time.current)
      # The child's row opens on the link.
      flash[:child_open] = @child.id
      redirect_to "#{PATH}#row-#{@child.id}"
    rescue Requests::Refused => e
      refused(e)
    end

    # POST /account/children/:id/parents/:parent_id/remove: removes a parent who joined through the
    # login's link.
    def remove_parent
      again = nil
      parent = once(done: -> { again = sent_again.parent_removed(@child, params[:parent_id]) }) do
        ::ParentLinks.remove(current_user, @child, params[:parent_id])
      end
      flash[:notice] = ::Student::ChildrenPage.parent_removed_notice(parent || again, @child)
      redirect_to PATH
    rescue Requests::Refused => e
      refused(e)
    end

    private

    # What was typed; a field left as the page showed it is what is saved now, as another phone, or the other
    # parent, may have changed it since the page was opened.
    def typed(field)
      value = text_param(field)
      value.present? && value == text_param(:"shown_#{field}") ? @child[field].to_s : value
    end

    # Back to the page, with the child's row open on the reason, beside the field it is about, and
    # (typed) what was typed in its form.
    def refused(error, typed: false)
      flash[:child_error] = error.message
      flash[:child_error_id] = @child.id
      flash[:child_error_field] = ::Student::ChildrenPage.field(error.code)
      if typed
        flash[:child_name] = text_param(:name).to_s.first(::Children::NAME_MAX)
        flash[:child_year] = params[:birth_year].to_s.first(4)
      end
      redirect_to "#{PATH}#row-#{@child.id}"
    end

    # Removing a child who isn't on the list goes back to it, which says so: pressed again after a lost answer, it is
    # what they wanted.
    def find_child
      @child = ::Student::ChildrenPage.find(current_user, params[:id])
      return if @child
      return redirect_to(PATH, notice: Copy.refusal("child_not_found")) if action_name == "remove"

      child_gone
    end

    def child_gone
      not_found(title: "This child isn't on your list", line: "They may have been taken off it since you opened the page.",
                way_on: [ ::Student::ChildrenPage::PATH, "Your children" ])
    end
  end
end
