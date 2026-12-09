module Student
  # "Your children", hicoach.app/account/children (spec, "Parents and children", 9 Dec 2026): the
  # children the login books for, with each one's name and birth year to change, removing one who
  # has never had a lesson or class booked, and adding a child. Every sentence is written here; the
  # view shows it as given.
  class ChildrenPage
    PATH = "/account/children".freeze

    # years: the birth years to choose from, with the child's own. removable: Children.removable?.
    # parents_line: who else is a parent, or nil. others: the parents the login can remove. invite:
    # the login's link that is still open, or nil. invite_path: where "Add another parent" posts,
    # or nil once the child has 4 parents.
    Child = Data.define(:id, :name, :birth_year, :age_line, :years, :removable, :path, :parents_line, :others, :invite,
                        :invite_path, :full_line)
    # A parent the login can remove.
    Other = Data.define(:name, :label, :remove_path)
    # A link to send: its address, as shown and in full, the sentence above it, and WhatsApp with
    # the message ready.
    Invite = Data.define(:line, :shown, :url, :whatsapp_url)

    # The login's child with that id, or nil.
    def self.find(user, id) = Children.of(user).find { _1.id == id.to_s }

    def initialize(user, now:)
      @user = user
      @now = now
    end

    def intro = "Add each child you book lessons for. A coach sees the child's name and the age they reach this year."
    def none_line = "You haven't added a child yet."
    def years = Children.years(@now)
    def name_max = Children::NAME_MAX

    def children
      @children ||= Children.of(@user).map do |child|
        path = "#{PATH}/#{child.id}"
        full = ParentLinks.full?(child)
        Child.new(id: child.id, name: child.name, birth_year: child.birth_year,
                  age_line: child.birth_year ? Copy.age_this_year(child.birth_year, @now) : "Birth year not given yet",
                  years: (years | [ child.birth_year ].compact).sort.reverse, removable: Children.removable?(@user, child),
                  path: path, parents_line: parents_line(child), others: others(child, path), invite: invite(child),
                  invite_path: ("#{path}/parent_link" unless full), full_line: (Copy.parent_limit(child.name) if full))
      end
    end

    def kept_line(child) = "#{child.name} has had a lesson or class booked, so #{child.name} stays on your list."

    def add_parent_label = "Add another parent"

    # Under "Add another parent".
    def add_parent_hint(child)
      "Makes a link to send to the other parent. They sign in, and can then book for #{child.name} and see and " \
        "change #{child.name}'s lessons."
    end

    def self.added_notice(child) = "#{child.name} is added."
    def self.changed_notice(child) = "#{child.name} is saved."
    def self.removed_notice(child) = "#{child.name} is removed."
    def self.parent_removed_notice(parent, child) = "#{parent.name} is no longer a parent of #{child.name}."

    private

    # "Parents: you and Tom Lee." when someone else is a parent too.
    def parents_line(child)
      names = ParentLinks.parents(child).reject { _1.id == @user.id }.map(&:name)
      "Parents: #{[ 'you', *names ].to_sentence}." if names.any?
    end

    def others(child, path)
      ParentLinks.removable_by(@user, child).map do |parent|
        Other.new(name: parent.name, label: "Remove #{parent.name} as a parent", remove_path: "#{path}/parents/#{parent.id}/remove")
      end
    end

    def invite(child)
      link = ParentLinks.open_for(@user, child, now: @now)
      return unless link

      shown = WebAddress.shown(link.url)
      message = "Join me as #{child.name}'s parent on HiCoach, so you can book and change #{child.name}'s lessons too: #{shown}"
      Invite.new(line: "Send this link to the other parent. It works once, until #{Copy.day(link.expires_at)}.",
                 shown: shown, url: link.url, whatsapp_url: "https://wa.me/?text=#{ERB::Util.url_encode(message)}")
    end
  end
end
