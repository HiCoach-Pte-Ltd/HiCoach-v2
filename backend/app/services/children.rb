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

  # Deletes the birth year of each child of these closed accounts who has no parent left with an account that isn't
  # closed; the name stays with the lessons (Joshua, P2). A parent is who acting_for has it. One whose account is switched
  # off still counts: it can be switched on again. Inside a closing, call it before anything else that a new parent's
  # link could wait for (ParentLinks.accept has the child's lock first).
  def self.forget_birth_years(closed)
    listed = [ GuardianLink.where(parent_id: closed.select(:id)), *paid_for_by(closed) ].flat_map { _1.distinct.pluck(:learner_id) }
    known = Learner.where(id: listed, user_id: nil).where.not(birth_year: nil)
    # Locked before the parents are read: with both closing at once, the second one sees that the first has gone.
    ids = known.order(:id).lock("FOR NO KEY UPDATE").pluck(:id)
    return if ids.empty?

    here = User.where(closed_at: nil)
    links = GuardianLink.where(learner_id: ids)
    unlinked = ids - links.pluck(:learner_id)
    kept = links.where(parent_id: here.select(:id)).pluck(:learner_id) |
           paid_for_by(here).flat_map { _1.where(learner_id: unlinked).distinct.pluck(:learner_id) }
    Learner.where(id: ids - kept).update_all(birth_year: nil)
  end

  def self.paid_for_by(users) = [ CoachStudent, Lesson ].map { _1.where(payer_id: users.select(:id)) }
  private_class_method :paid_for_by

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

  # The child the block finds, whom nobody can take off a list (remove) until this transaction has booked for them. One
  # taken off since the block found them is looked for again: they may not be this login's to book for any more.
  def self.kept
    child = yield or return

    Learner.lock("FOR KEY SHARE").find_by(id: child.id)
    Learner.uncached { yield }
  end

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
    child = kept { named(user, name) }
    return create(user, name, year || refuse("child_birth_year", Copy.child_birth_year(name))) unless child

    parent!(user, child)
    child.update!(birth_year: year) if year && child.birth_year.nil?
    GuardianLink.find_or_create_by!(parent: user, learner: child)
    child
  end

  # Changes a child's name and birth year. The year the child already has stays allowed.
  # shown: { name:, birth_year: }, what the page or the app showed of what it sends; one changed since by somebody else
  # is refused (child_changed) with what it is now. Without it (an older app) nothing is compared.
  def self.change(user, child, name:, birth_year:, now:, shown: {})
    parent!(user, child)
    name = name!(name)
    year = child.birth_year && birth_year.to_s == child.birth_year.to_s ? child.birth_year : year!(birth_year, now, name)
    other = named(user, name)
    refuse("child_twice", Copy.child_twice(other.name)) if other && other.id != child.id

    child.with_lock do
      now_words = { name: [ "name", name ], birth_year: [ "birth year", year ] }.filter_map do |field, (word, sent)|
        is = child[field].to_s
        "The #{word} now: #{is}." if shown[field].is_a?(String) && ![ shown[field].strip, sent.to_s ].include?(is)
      end
      refuse("child_changed", [ Copy.changed_since("somebody"), *now_words ].join(" ")) if now_words.any?
      child.update!(name: name, birth_year: year)
    end
    child
  end

  # Whether the child has ever had a lesson or class booked, or is one of a coach's students. A holiday
  # alone isn't one: it goes with the child.
  def self.used?(child)
    [ Lesson, RecurringSeries, GroupClassPlace, GroupClassMember, CoachStudent ].any? { _1.exists?(learner_id: child.id) }
  end

  # Whether the login pays for anything of the child's: a lesson, a weekly lesson, a class place, or
  # a coach's lessons.
  def self.pays_for?(user, child)
    [ Lesson, RecurringSeries, GroupClassPlace, GroupClassMember, CoachStudent ].any? { _1.exists?(learner_id: child.id, payer_id: user.id) }
  end

  # A weekly series that is still running (still books lessons ahead), as against one declined,
  # cancelled, ended or turned into a class.
  SERIES_RUNNING = %w[waiting_for_coach waiting_for_student active].freeze

  # Whether the login pays for a lesson or class of the child's that is still to come: an open lesson
  # not yet ended, a running weekly series, a confirmed place in a class still to come, or a running
  # weekly class. A lesson they paid for that is already over does not count, nor does unused credit,
  # nor being the coach's student for the child, which every booking makes and nothing ends (question
  # P53, waits for Joshua; before, anything they had ever paid for kept the child).
  def self.owes_ahead?(user, child, now)
    Lesson.where(learner_id: child.id, payer_id: user.id, status: Lesson::OPEN_STATUSES).where("ends_at > ?", now).exists? ||
      RecurringSeries.where(learner_id: child.id, payer_id: user.id, status: SERIES_RUNNING).exists? ||
      # Also one whose payment their bank is still approving: their card is charged once it does.
      GroupClassPlace.where(status: %w[confirmed paying giving], learner_id: child.id, payer_id: user.id)
                     .where(group_class_id: GroupClass.where.not(status: "cancelled").where("ends_at > ?", now)).exists? ||
      GroupClassMember.confirmed.where(learner_id: child.id, payer_id: user.id)
                      .joins(:group_class_series).exists?(group_class_series: { status: "active" })
  end

  # Another parent who can still act: a shut account (closed or switched off) is left out, so a child
  # with only a shut co-parent left follows the only-parent rule and can't be stranded with nobody
  # (question P53, waits for Joshua). ParentLinks.parents leaves shut accounts out the same way.
  def self.other_parents?(user, child)
    child.guardian_links.where.not(parent_id: user.id).where.not(parent_id: Identity::Access.shut.select(:id)).exists?
  end

  # Another parent whose account isn't closed for good: a switched-off one counts here, because they
  # may be switched on again (question P53, waits for Joshua). Used when taking a child off a list to
  # decide whether the child stays for someone else: a switched-off co-parent keeps the child (only
  # this parent's link goes), where a closed one, which never opens again, lets an unused child go.
  def self.other_parents_not_closed?(user, child)
    child.guardian_links.where.not(parent_id: user.id).where.not(parent_id: Identity::Access.closed.select(:id)).exists?
  end

  # Whether the login can take the child off their list. An only parent: a child who has never had
  # a lesson or class booked. With another parent (ParentLinks): a child they pay for nothing still
  # to come, so a lesson they paid for that is already over no longer holds them (question P53).
  def self.removable?(user, child, now: Time.current)
    other_parents?(user, child) ? !owes_ahead?(user, child, now) : !used?(child)
  end

  # Takes the child off the login's list. The child is deleted only when no other parent is left who
  # could come back for it (so a switched-off co-parent, who may be switched on again, keeps the
  # child; only this parent's link goes). With another parent linked, only this parent's link goes.
  # Under the child's lock: with both parents leaving at once, the second is an only parent, and a booking that is
  # going through is seen.
  def self.remove(user, child)
    ActiveRecord::Base.transaction do
      # They come off the waiting lists they are on: before the child is locked, as whoever gives a place from one
      # has the coach's lock first.
      ParentLinks.leave_lines(user, child, Time.current)
      child.lock!
      unless removable?(user, child)
        refuse("child_in_use", other_parents?(user, child) ? Copy.child_still_paid_for(child.name) : Copy.child_in_use(child.name))
      end

      waits = GroupClassWait.where(learner_id: child.id)
      # The child stays if any other parent is left who could come back for it: an active co-parent
      # plainly keeps it, and one who is only switched off keeps it too, since they may be switched on
      # again (other_parents_not_closed?). Only when the one other parent has closed for good, or there
      # is none, does an unused child go. other_parents? is asked first, as the plain active-co-parent
      # case and the point a removal racing with another is stopped at (LockOrderTest).
      if other_parents?(user, child) || other_parents_not_closed?(user, child)
        waits.where(payer_id: user.id).delete_all
        child.guardian_links.where(parent_id: user.id).destroy_all
      else
        waits.delete_all
        child.destroy!
      end
    end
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
