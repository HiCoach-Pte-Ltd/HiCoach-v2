module Student
  # "Your children", hicoach.app/account/children (spec, "Parents and children", 9 Dec 2026): the
  # children the login books for, with each one's name and birth year to change, removing one who
  # has never had a lesson or class booked, and adding a child. Every sentence is written here; the
  # view shows it as given.
  class ChildrenPage
    PATH = "/account/children".freeze

    # years: the birth years to choose from, with the child's own. removable: no lesson or class yet.
    Child = Data.define(:id, :name, :birth_year, :age_line, :years, :removable, :path)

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
        Child.new(id: child.id, name: child.name, birth_year: child.birth_year,
                  age_line: child.birth_year ? Copy.age_this_year(child.birth_year, @now) : "Birth year not given yet",
                  years: (years | [ child.birth_year ].compact).sort.reverse, removable: !Children.used?(child),
                  path: "#{PATH}/#{child.id}")
      end
    end

    def kept_line(child) = "#{child.name} has had a lesson or class booked, so #{child.name} stays on your list."

    def self.added_notice(child) = "#{child.name} is added."
    def self.changed_notice(child) = "#{child.name} is saved."
    def self.removed_notice(child) = "#{child.name} is removed."
  end
end
