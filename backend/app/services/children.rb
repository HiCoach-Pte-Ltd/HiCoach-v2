# The children a login books for (spec, "Roles and features": parent accounts; "Parents and children",
# 9 Dec 2026). A child is a learner with no login of their own: the parent's account does
# everything. A child is added with a name and a birth year, wherever a new child is named: on
# "Your children", the booking page, a lesson link for a child and a group class.
#
# A child can have more than one parent (ParentLinks, "Add another parent").
#
# Refused (Requests::Refused): child_name (empty, or over 80 characters), child_birth_year (not one
# of the years offered), child_twice (the parent already has a child of that name), child_in_use
# (removing a child who has had a lesson or class booked), not_parent (the child has parents, and the
# login is no longer one of them).
module Children
  # A child is under 18: the years offered run from this year back this far.
  MAX_AGE = 17
  NAME_MAX = 80

  # The login's children, by name: those it is a parent of, or already pays a coach for.
  def self.of(user)
    ids = GuardianLink.where(parent_id: user.id).pluck(:learner_id) | CoachStudent.where(payer_id: user.id).pluck(:learner_id) |
          Lesson.where(payer_id: user.id).distinct.pluck(:learner_id)
    Learner.where(id: ids, user_id: nil).order(:name, :created_at).to_a
  end

  # The children the login acts for: books for, changes, sets holidays for. A parent another parent
  # removed (ParentLinks.remove) may still have the child on their list, because they paid for a
  # lesson, but no longer acts for them. Whoever pays acts for a child nobody is linked to yet.
  def self.acting_for(user)
    children = of(user)
    linked = GuardianLink.where(learner_id: children.map(&:id)).pluck(:learner_id, :parent_id).group_by(&:first)
    children.select { |child| linked[child.id].nil? || linked[child.id].any? { |_, parent_id| parent_id == user.id } }
  end

  # Of these pairs of a learner and the one who pays (CoachStudent), those where the payer still acts for the
  # learner, as acting_for has it.
  def self.acting(pairs)
    linked = GuardianLink.where(learner_id: pairs.map(&:learner_id)).pluck(:learner_id, :parent_id).group_by(&:first)
    pairs.select { |pair| linked[pair.learner_id].nil? || linked[pair.learner_id].any? { |_, parent_id| parent_id == pair.payer_id } }
  end

  # Refuses a login that no longer acts for the child (not_parent).
  def self.parent!(user, child)
    links = GuardianLink.where(learner_id: child.id)
    refuse("not_parent", Copy.not_parent(child.name)) if links.exists? && !links.exists?(parent_id: user.id)
  end

  # The login's child of that name (any case), or nil.
  def self.named(user, name) = of(user).find { _1.name.casecmp?(name.to_s.strip) }

  # The birth years offered, this year first (Singapore time).
  def self.years(now)
    this_year = now.in_time_zone("Asia/Singapore").year
    (this_year - MAX_AGE..this_year).to_a.reverse
  end

  # The birth year given, if it is one of the years offered; else nil.
  def self.year(value, now)
    year = Integer(value.to_s, 10, exception: false)
    year if year && years(now).include?(year)
  end

  # Adds a child on "Your children".
  def self.add(user, name:, birth_year:, now:)
    name = name!(name)
    year = year!(birth_year, now, name)
    existing = named(user, name)
    refuse("child_twice", Copy.child_twice(existing.name)) if existing

    create(user, name, year)
  end

  # The login's child of that name, or a new one: where a parent types a child's name while
  # booking. A new child needs the birth year; one they already have keeps theirs, and gets the
  # year given if it had none.
  def self.find_or_add(user, name:, birth_year:, now:)
    name = name!(name)
    year = year(birth_year, now)
    child = named(user, name)
    return create(user, name, year || refuse("child_birth_year", Copy.child_birth_year(name))) unless child

    parent!(user, child)
    child.update!(birth_year: year) if year && child.birth_year.nil?
    GuardianLink.find_or_create_by!(parent: user, learner: child)
    child
  end

  # Changes a child's name and birth year. The year the child already has stays allowed.
  def self.change(user, child, name:, birth_year:, now:)
    parent!(user, child)
    name = name!(name)
    year = child.birth_year && birth_year.to_s == child.birth_year.to_s ? child.birth_year : year!(birth_year, now, name)
    other = named(user, name)
    refuse("child_twice", Copy.child_twice(other.name)) if other && other.id != child.id

    child.update!(name: name, birth_year: year)
    child
  end

  # Whether the child has ever had a lesson or class booked, or is one of a coach's students. A holiday
  # alone isn't one: it goes with the child.
  def self.used?(child)
    [ Lesson, RecurringSeries, GroupClassPlace, GroupClassMember, CoachStudent ].any? { _1.exists?(learner_id: child.id) }
  end

  # A weekly lesson that is still running (not declined, cancelled, ended or turned into a class).
  SERIES_RUNNING = %w[waiting_for_coach waiting_for_student active].freeze

  # Whether the login still pays for something of the child's that is STILL TO COME (question P53,
  # waits for Joshua): a lesson that hasn't ended, a weekly lesson still running, a place in a class
  # that hasn't ended, or a place in a weekly class. A lesson that is over doesn't count, so a parent
  # who separates can leave a child once nothing is still ahead. A coach-student link on its own
  # (CoachStudent) doesn't count either: it is only the mark of a past booking, not a thing to come.
  # Credit isn't counted here, because it is held per coach and sport, not per child.
  def self.owes_ahead?(user, child, now)
    Lesson.where(learner_id: child.id, payer_id: user.id, status: Lesson::OPEN_STATUSES).where("ends_at > ?", now).exists? ||
      RecurringSeries.where(learner_id: child.id, payer_id: user.id, status: SERIES_RUNNING).exists? ||
      GroupClassPlace.confirmed.where(learner_id: child.id, payer_id: user.id)
                     .where(group_class_id: GroupClass.where.not(status: "cancelled").where("ends_at > ?", now)).exists? ||
      GroupClassMember.confirmed.where(learner_id: child.id, payer_id: user.id).exists?
  end

  def self.other_parents?(user, child) = child.guardian_links.where.not(parent_id: user.id).exists?

  # Whether this login is a parent of the child now. A parent another parent (or staff) removed may
  # still have the child on their list, because they paid for a lesson, but is no longer a parent.
  def self.linked?(user, child) = child.guardian_links.exists?(parent_id: user.id)

  # Whether the login can take the child off their list. A removed parent can't: the child only
  # shows for them because they paid, and the page tells them so (Copy.not_parent). An only parent:
  # a child who has never had a lesson or class booked. With another parent (ParentLinks): a child
  # they pay for nothing still to come (question P53, waits for Joshua; before, anything they had
  # ever paid for kept the child).
  def self.removable?(user, child, now: Time.current)
    return false if child.guardian_links.exists? && !linked?(user, child)

    other_parents?(user, child) ? !owes_ahead?(user, child, now) : !used?(child)
  end

  # Takes the child off the login's list, under the child's lock (with both parents leaving at once,
  # the second is then an only parent, and a booking going through is seen). An only parent's child
  # is deleted; with another parent linked, only this parent's link goes, and the child stays theirs.
  def self.remove(user, child, now: Time.current)
    child.with_lock do
      refuse("child_in_use", Copy.child_in_use(child.name, still_ahead: other_parents?(user, child))) unless removable?(user, child, now: now)

      if other_parents?(user, child)
        child.guardian_links.where(parent_id: user.id).destroy_all
      else
        GroupClassWait.where(learner_id: child.id).delete_all
        child.destroy!
      end
    end
    # Their places in line for the child are given up as a parent ParentLinks removes gives theirs
    # up, so none is given to them and charged later. Outside the child's lock, because it takes each
    # coach's lock and nothing may hold the child's lock and a coach's at once (a booking holds the
    # coach's and waits on the child). The child is gone in the only-parent case, its lines with it.
    ParentLinks.leave_lines(user, child, now) unless child.destroyed?
    child
  rescue ActiveRecord::RecordNotFound
    child # removed already, by a second press or the other parent
  end

  def self.create(user, name, year)
    child = Learner.create!(name: name, birth_year: year)
    GuardianLink.create!(parent: user, learner: child)
    user.update!(roles: user.roles | [ "parent" ])
    child
  end
  private_class_method :create

  def self.name!(name)
    name = name.to_s.squish
    refuse("child_name", Copy.refusal("child_name")) if name.empty? || name.length > NAME_MAX
    name
  end
  private_class_method :name!

  def self.year!(value, now, name)
    year(value, now) || refuse("child_birth_year", Copy.child_birth_year(name))
  end
  private_class_method :year!

  def self.refuse(code, message)
    raise Requests::Refused.new(code, message)
  end
  private_class_method :refuse
end
