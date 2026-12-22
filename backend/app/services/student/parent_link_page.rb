module Student
  # An "Add another parent" link's page, hicoach.app/parent/<code> (spec, "Parents and children",
  # 9 Dec 2026): who asks, for which child, and "Join". Every sentence is written here; the view
  # shows it as given.
  class ParentLinkPage
    def initialize(invite, user, now:)
      @invite = invite
      @user = user
      @now = now
    end

    # ParentLinks.state: :open, :already, :used, :expired, :closed, :own or :full.
    def state = @state ||= ParentLinks.state(@invite, @user, now: @now)
    def open? = state == :open
    def signed_in? = @user.present?
    # "Your children" is the way on: the child is there, or the login's own link and a new one are.
    def to_children? = state == :already || ParentLinks.own?(@invite, @user)

    def child_name = @invite.learner.name
    def sender_name = @invite.invited_by.name
    def join_path = "/parent/#{@invite.display_code}/join"
    def page_path = "/parent/#{@invite.display_code}"
    def children_path = ChildrenPage::PATH

    def title
      case state
      when :open then "Join as #{child_name}'s parent"
      when :already then "You're a parent of #{child_name}"
      else "This link can't be used"
      end
    end

    # The sentences under the title.
    def lines
      case state
      when :open
        sender = Copy.first_name(sender_name)
        [ "#{sender_name} asks you to join as a parent of #{child_name} on HiCoach.",
          "You'll be able to book lessons for #{child_name}, and to see, cancel and move #{child_name}'s lessons.",
          "Lessons #{sender} booked stay on #{sender}'s card. You pay for the lessons you book." ]
      when :already then [ "#{child_name} is on your list of children." ]
      else [ ParentLinks.closed_line(@invite, state, @user) ]
      end
    end

    def join_label = "Join as #{child_name}'s parent"
    def sign_in_heading = "Sign in to join"

    def self.joined_notice(child) = "You're now a parent of #{child.name}."
  end
end
