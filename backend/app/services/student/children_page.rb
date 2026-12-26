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
    # editable: whether they may change the name and year; a parent another parent removed may not.
    # invite_path: where "Add another parent" posts, or nil once the child has 4 parents.
    Child = Data.define(:id, :name, :birth_year, :age_line, :years, :removable, :path, :parents, :parents_line, :others,
                        :editable, :invite, :invite_path, :full_line)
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

    def intro
      [ "Add each child you book lessons for. A coach sees the child's name and the age they reach this year.",
        ("Lessons moved from the old HiCoach app stay in your name, also when they're for a child." if moved_lessons?) ]
        .compact.join(" ")
    end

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
                  years: (years | [ child.birth_year ].compact).sort.reverse, removable: mine && Children.removable?(@user, child),
                  path: path, parents: parents, parents_line: parents_line(parents), others: (mine ? others(child, path) : []), editable: mine, invite: (invite(child) if mine),
                  invite_path: ("#{path}/parent_link" if mine && !full), full_line: mine ? (Copy.parent_limit(child.name) if full) : Copy.not_parent(child.name))
      end
    end

    # With another parent, only what they pay for that is still to come keeps the child (P53).
    def kept_line(child)
      return Copy.child_still_paid_for(child.name) if child.parents.any?

      "#{child.name} has had a lesson or class booked, so #{child.name} stays on your list."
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
      others = child.parents.map(&:name)
      return [ "#{child.name} comes off your list." ] if others.empty?

      # A co-parent who paid for one of the child's lessons keeps the child on their list after they
      # stop being a parent (they still see and pay for what they booked), so say what really happens
      # rather than that the child comes off their list (P53).
      if Children.pays_for?(@user, child)
        [ "You stop being #{child.name}'s parent: you can no longer book for #{child.name} or see the lessons and classes #{child.name}'s other parents book.",
          "The lessons and class places you paid for stay on your pages, so #{child.name} stays on your list." ]
      else
        [ "#{child.name} comes off your list and stays on #{others.map { "#{_1}'s" }.to_sentence}." ]
      end
    end

    def remove_parent_lines(parent, child)
      first = Copy.first_name(parent.name)
      in_line = "#{first}'s places in line for #{child.name} are given up. Nothing is charged." if in_line?(parent, child)
      [ "#{parent.name} can no longer book for #{child.name} or see the lessons and classes others book for #{child.name}.",
        "Lessons and class places #{first} booked stay with #{first}, who still sees them and pays for them. #{first} is told.", in_line ].compact
    end

    # Under "Add another parent".
    def add_parent_hint(child)
      "Makes a link to send to the other parent. They sign in, and can then book for #{child.name} and see and " \
        "change #{child.name}'s lessons."
    end

    def self.added_notice(child) = "#{child.name} is added."
    def self.changed_notice(child) = "#{child.name} is saved."
    # Whoever paid for a lesson of the child's keeps the child on their list (remove_lines).
    def self.removed_notice(user, child)
      Children.of(user).include?(child) ? "You're no longer #{child.name}'s parent on HiCoach." : "#{child.name} is removed."
    end
    def self.parent_removed_notice(parent, child) = "#{parent.name} is no longer a parent of #{child.name}."

    private

    # The old app had no children, so a parent's lessons came over in the parent's own name, and nobody can change that on a
    # lesson. Said while one is still to come, or a week of a weekly one that came over.
    def moved_lessons?
      came = ->(table) { V1Import.where(v2_table: table).select(:v2_id) }
      ahead = Lesson.where(payer: @user, learner: Learner.where(user: @user), status: Lesson::OPEN_STATUSES, starts_at: @now..)
      ahead.where(id: came.("lessons")).or(ahead.where(recurring_series_id: came.("recurring_series"))).exists?
    end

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
