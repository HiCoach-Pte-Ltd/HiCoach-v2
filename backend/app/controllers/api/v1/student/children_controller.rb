module Api
  module V1
    module Student
      # "Your children" in the app (piece A9; spec, "Parents and children"): the services and sentences of
      # hicoach.app/account/children (Web::ChildrenController). A login sees and changes only its own children
      # (Children.of); any other id is "not found". Each change answers with hicoach.app's notice and the whole
      # screen again, so the app redraws from one answer.
      class ChildrenController < StudentController
        before_action :find_child, except: %i[index create]
        rescue_from(::Requests::Refused) { |e| render_error e.http_status, e.code, e.message }
        # Removed by another request after find_child.
        rescue_from(ActiveRecord::RecordNotFound) { not_found }

        # GET /api/v1/student/children
        def index
          render json: screen.call
        end

        # POST /api/v1/student/children {name, birth_year}
        def create
          asked = { name: text_param(:name), birth_year: params[:birth_year], now: Time.current }
          again = nil
          child = once(done: -> { again = sent_again.child_added(**asked) }) { ::Children.add(current_user, **asked) }
          answer(::Student::ChildrenPage.added_notice(child || again), :created)
        end

        # PATCH /api/v1/student/children/:id {name, birth_year}: what isn't sent stays as it is now.
        def update
          ::Children.change(current_user, @child, name: params.key?(:name) ? text_param(:name) : @child.name,
                                                  birth_year: params.fetch(:birth_year, @child.birth_year), now: Time.current,
                                                  shown: { name: params[:shown_name], birth_year: params[:shown_birth_year] })
          answer(::Student::ChildrenPage.changed_notice(@child))
        end

        # DELETE /api/v1/student/children/:id
        def destroy
          ::Children.remove(current_user, @child)
          answer(::Student::ChildrenPage.removed_notice(current_user, @child))
        end

        # POST /api/v1/student/children/:id/parent_link: "Add another parent", the link to send (the one still
        # open, or a new one).
        def parent_link
          ::ParentLinks.create(current_user, @child, now: Time.current)
          screen = self.screen
          render json: { link: screen.link(@child.id), screen: screen.call }
        end

        # DELETE /api/v1/student/children/:id/parents/:parent_id: removes a parent who joined through the
        # login's link.
        def remove_parent
          again = nil
          parent = once(done: -> { again = sent_again.parent_removed(@child, params[:parent_id]) }) do
            ::ParentLinks.remove(current_user, @child, params[:parent_id])
          end
          answer(::Student::ChildrenPage.parent_removed_notice(parent || again, @child))
        end

        private

        def find_child
          @child = ::Student::ChildrenPage.find(current_user, params[:id])
          not_found unless @child
        end

        def screen = ::Student::App::ChildrenScreen.new(current_user, now: Time.current)

        def answer(notice, status = :ok)
          render json: { notice: notice, screen: screen.call }, status: status
        end

        def not_found = render_error(:not_found, "not_found", Copy.refusal("child_not_found"))
      end
    end
  end
end
