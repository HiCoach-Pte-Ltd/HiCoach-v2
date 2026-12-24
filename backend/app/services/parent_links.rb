# "Add another parent" (spec, "Parents and children", 9 Dec 2026). Lisa makes a link for her
# daughter Chloe and sends it to her husband Tom. The link works once and for 7 days. Tom opens it,
# signs in and joins as a parent of Chloe: Chloe is then one of his children too. A child has at
# most 4 parents.
#
# Who can take a parent off a child again: the parent who sent the link they joined through (Lisa
# removes Tom), and each parent themself (Children.remove). Tom can't remove Lisa. Once Lisa has removed Tom,
# the parents Tom added count as hers, so she can remove them too; they stay until she does.
#
# Refused (Requests::Refused): parent_limit (the child has 4 parents), parent_link_closed (a link
# that is used, has ended, is the login's own, whose child is full, or whose sender is no longer a
# parent of the child or has had their account switched off), not_parent (Children.parent!),
# parent_remove (removing a parent the login didn't add).
module ParentLinks
  MAX_PARENTS = 4
  DAYS = 7

  # The child's parents, the first to join first. One whose account is shut is left out, here and below, and takes
  # none of the places. shortcut: switched on again after others took the places, they make one more than
  # MAX_PARENTS, until this matters to anyone.
  def self.parents(child) = links(child).map(&:parent)

  def self.full?(child) = links(child).size >= MAX_PARENTS

  # The login's link for the child that can still be used, or nil.
  def self.open_for(user, child, now:)
    ParentInvite.where(learner: child, invited_by: user, used_at: nil).where("expires_at > ?", now).order(:created_at).last
  end

  # The link to send: the one still open, or a new one. The login is one of the child's parents
  # (the caller has checked that the child is theirs).
  def self.create(user, child, now:)
    child.with_lock do
      Children.parent!(user, child)
      GuardianLink.find_or_create_by!(parent: user, learner: child)
      refuse("parent_limit", Copy.parent_limit(child.name)) if full?(child)

      open_for(user, child, now: now) || ParentInvite.create!(learner: child, invited_by: user, expires_at: now + DAYS.days)
    end
  end

  # What the link's page shows this login (nil when signed out):
  #   :already  they are a parent of the child
  #   :used     the link has been used
  #   :expired  its 7 days are over
  #   :closed   the parent who sent it is no longer the child's parent, or has had their account
  #             switched off since (Identity::Access)
  #   :own      it is the link they sent
  #   :full     the child has 4 parents
  #   :open     they can join
  def self.state(invite, user, now:)
    own = own?(invite, user)
    return :already if user && !own && GuardianLink.exists?(parent_id: user.id, learner_id: invite.learner_id)
    return :used if invite.used_at
    return :expired if invite.expires_at <= now
    return :closed if Identity::Access.refused?(invite.invited_by) || !GuardianLink.exists?(parent_id: invite.invited_by_id, learner_id: invite.learner_id)
    return :own if own
    return :full if full?(invite.learner)

    :open
  end

  def self.own?(invite, user) = user.present? && invite.invited_by_id == user.id

  # The login joins as a parent of the link's child, and the child's other parents are told, who read the name on
  # "Your children" too (parent_joined). Someone who is a parent already changes nothing. Returns the child.
  def self.accept(invite, user, now:)
    child = invite.learner
    child.with_lock do
      invite.reload
      found = state(invite, user, now: now)
      next child if found == :already

      refuse("parent_link_closed", closed_line(invite, found, user)) unless found == :open
      GuardianLink.create!(parent: user, learner: child, invited_by: invite.invited_by)
      invite.update!(used_at: now, used_by: user)
      user.update!(roles: user.roles | [ "parent" ])
      (parents(child) - [ user ]).each do
        Notify.record(user: _1, kind: "parent_joined", data: { learner_name: child.name, parent_name: user.name })
      end
      child
    end
  end

  # Why a link can't be used, as its page and a refusal say it to this login (nil when signed out).
  def self.closed_line(invite, state, user)
    own = own?(invite, user)
    return Copy.not_parent(invite.learner.name) if own && !GuardianLink.exists?(parent_id: user.id, learner_id: invite.learner_id)

    again = own ? "Make a new one under Your children." : "Ask #{Copy.first_name(invite.invited_by.name)} for a new one."
    case state
    when :used then "This link has already been used. #{again}"
    when :expired then "This link ended on #{Copy.day(invite.expires_at)}. #{again}"
    when :closed then "This link has ended. Ask one of the child's parents for a new one." # who sent it can't make one
    when :own then "This is your own link. Send it to the other parent: it works once, until #{Copy.day(invite.expires_at)}."
    when :full then Copy.parent_limit(invite.learner.name)
    end
  end

  # The parents of the child the login can remove: the ones who joined through the login's links.
  def self.removable_by(user, child)
    links(child).select { _1.invited_by_id == user.id && _1.parent_id != user.id }.map(&:parent)
  end

  # The login removes a parent who joined through their link. The lessons that parent booked stay
  # theirs. Their places in line for the child are given up, so none is given to them, and charged, later. They
  # are told (parent_removed). Returns the parent removed.
  def self.remove(user, child, parent_id, now: Time.current)
    # The child's row is locked, as when a parent leaves (Children.remove): one of the two parents always stays.
    parent = child.with_lock do
      Children.parent!(user, child)
      link = child.guardian_links.where(invited_by_id: user.id).where.not(parent_id: user.id).find_by(parent_id: parent_id.to_s)
      refuse("parent_remove", Copy.refusal("parent_remove")) unless link

      parent = link.parent
      child.guardian_links.where(invited_by_id: parent.id).update_all(invited_by_id: user.id)
      link.destroy!
      parent
    end
    leave_lines(parent, child, now)
    Notify.record(user: parent, kind: "parent_removed", data: { learner_name: child.name, parent_name: user.name })
    parent
  end

  def self.links(child)
    child.guardian_links.where.not(parent_id: Identity::Access.shut.select(:id)).includes(:parent).order(:created_at, :id).to_a
  end
  private_class_method :links

  # Inside each coach's lock, as leaving a line is (GroupClasses::WaitingList.leave): a place being given right
  # now is given before this, or not at all. Public so staff removing a parent (Admin::ParentRemovals)
  # gives up the same places the same way (question P53, waits for Joshua).
  def self.leave_lines(parent, child, now)
    waits = GroupClassWait.waiting.where(payer: parent, learner: child)
    CoachProfile.where(id: GroupClass.where(id: waits.select(:group_class_id)).select(:coach_profile_id)).order(:id).each do |coach|
      CoachLock.with(coach) { waits.where(group_class: GroupClass.where(coach_profile: coach)).finish!("left", now: now) }
    end
  end

  def self.refuse(code, message)
    raise Requests::Refused.new(code, message)
  end
  private_class_method :refuse
end
