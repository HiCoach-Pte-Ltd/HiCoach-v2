module Student
  # "Your children", hicoach.app/account/children (spec, "Parents and children", 9 Dec 2026): the
  # children the login books for, with each one's name and birth year to change, removing one who
  # has never had a lesson or class booked, and adding a child. Every sentence is written here; the
  # view shows it as given.
  class ChildrenPage
    PATH = "/account/children".freeze

    # years: the birth years to choose from, with the child's own. removable: Children.removable?.
    # parents: the child's other parents. parents_line: who else is a parent, or nil. others: the
    # parents the login can remove. invite: the login's link that is still open, or nil.
    # invite_path: where "Add another parent" posts, or nil once the child has 4 parents.
    Child = Data.define(:id, :name, :birth_year, :age_line, :years, :removable, :path, :parents, :parents_line, :others,
                        :invite, :invite_path, :full_line, :kept_line)
    # One of the child's other parents.
    Parent = Data.define(:id, :name)
    # A parent the login can remove.
    Other = Data.define(:id, :name, :label, :remove_path)
    # A link to send: its address, as shown and in full, the sentence above it, when it stops
    # working, and WhatsApp with the message ready.
    Invite = Data.define(:line, :shown, :url, :expires_at, :whatsapp_url)

    # The login's child with that id, or nil.
    def self.find(user, id) = Children.of(user).find { _1.id == id.to_s }

    # What the list says beside the child's name: "9 this year".
    def self.age_line(child, now) = child.birth_year ? Copy.age_this_year(child.birth_year, now) : "Birth year not given yet"

    def initialize(user, now:)
      @user = user
      @now = now
    end

    # Which field of the form a refusal is about, so the page says it beside that field; nil for one
    # about the child as a whole (can't be removed, the parent limit).
    FIELDS = { "child_name" => "name", "child_twice" => "name", "child_birth_year" => "birth_year" }.freeze
    def self.field(code) = FIELDS[code]

    def title = "Your children"
    def intro = "Add each child you book lessons for. A coach sees the child's name and the age they reach this year."
    def none_line = "You haven't added a child yet"
    def none_hint = "Add one below, and you can then book lessons for them."
    def years = Children.years(@now)
    def name_max = Children::NAME_MAX

    def children
      @children ||= Children.of(@user).map do |child|
        mine = acting_for.include?(child)
        path = "#{PATH}/#{child.id}"
        full = ParentLinks.full?(child)
        parents = (mine ? ParentLinks.parents(child) : []).reject { _1.id == @user.id }.map { Parent.new(id: _1.id, name: _1.name) }
        Child.new(id: child.id, name: child.name, birth_year: child.birth_year, age_line: self.class.age_line(child, @now),
                  years: (years | [ child.birth_year ].compact).sort.reverse, removable: Children.removable?(@user, child, now: @now),
                  path: path, parents: parents, parents_line: parents_line(parents), others: (mine ? others(child, path) : []), invite: (invite(child) if mine),
                  invite_path: ("#{path}/parent_link" if mine && !full), full_line: mine ? (Copy.parent_limit(child.name) if full) : Copy.not_parent(child.name),
                  kept_line: kept_line(child, mine))
      end
    end

    # Why the child stays on the list when they can't be taken off, or nil when it isn't the login's
    # to take off (a removed parent, who sees Copy.not_parent instead). A parent with another parent
    # stays because they still pay for something to come (P53); an only parent, because the child has
    # a lesson on record.
    def kept_line(child, mine)
      return unless mine

      if Children.other_parents?(@user, child)
        "You still pay for a lesson or class of #{child.name}'s that is still to come, so you can leave #{child.name} once that's over."
      else
        "#{child.name} has had a lesson or class booked, so #{child.name} stays on your list."
      end
    end

    def add_parent_label = "Add another parent"

    # The page's labels and buttons.
    def name_label = "Name"
    def year_label = "Birth year"
    def year_prompt = "Choose a year"
    def save_label = "Save"
    def remove_label(child) = "Remove #{child.name}"
    def send_label = "Send on WhatsApp"
    def add_title = "Add a child"
    def new_name_label = "Child's name"
    def add_label = "Add child"
    def keep_label(name) = "Keep #{name}"

    # Removing asks first, as the app does: "Remove Ethan?", what it does, then the button.
    def question(label) = "#{label}?"

    def remove_lines(child)
      others = child.parents.map { "#{_1.name}'s" }
      [ "#{child.name} comes off your list#{" and stays on #{others.to_sentence}" if others.any?}." ]
    end

    def remove_parent_lines(parent, child)
      first = Copy.first_name(parent.name)
      in_line = "#{first}'s places in line for #{child.name} are given up. Nothing is charged." if in_line?(parent, child)
      [ "#{parent.name} can no longer book for #{child.name} or see the lessons others book for #{child.name}.",
        "Lessons #{first} booked stay with #{first}, who still sees them and pays for them. #{first} is told.", in_line ].compact
    end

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

    def in_line?(parent, child) = GroupClassWait.waiting.exists?(payer_id: parent.id, learner_id: child.id)

    # The rest are only on the list: another parent removed this login as their parent.
    def acting_for = @acting_for ||= Children.acting_for(@user)

    # "Parents: you and Tom Lee." when someone else is a parent too.
    def parents_line(parents)
      "Parents: #{[ 'you', *parents.map(&:name) ].to_sentence}." if parents.any?
    end

    def others(child, path)
      ParentLinks.removable_by(@user, child).map do |parent|
        Other.new(id: parent.id, name: parent.name, label: "Remove #{parent.name} as a parent", remove_path: "#{path}/parents/#{parent.id}/remove")
      end
    end

    def invite(child)
      link = ParentLinks.open_for(@user, child, now: @now)
      return unless link

      shown = WebAddress.shown(link.url)
      message = "Join me as #{child.name}'s parent on HiCoach, so you can book and change #{child.name}'s lessons too: #{shown}"
      Invite.new(line: "Send this link to the other parent. It works once, until #{Copy.day(link.expires_at)}.",
                 shown: shown, url: link.url, expires_at: link.expires_at, whatsapp_url: "https://wa.me/?text=#{ERB::Util.url_encode(message)}")
    end
  end
end
