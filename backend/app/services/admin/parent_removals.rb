module Admin
  # Staff take a parent off a child (question P53, waits for Joshua). When two parents separate and
  # neither can take the other off (only the parent who sent the link can, and only each parent
  # themself), staff can remove a parent, with a reason and a record (ParentRemoval). Only the parent
  # link goes: lessons that parent booked stay theirs, and the child stays the other parents'. The
  # removed parent is told, as when another parent removes them (parent_removed).
  #
  # What proof staff ask for before they do this is Joshua's to say (P53), so this records a typed
  # reason and leaves the proof policy open. A child must keep at least one parent.
  module ParentRemovals
    def self.remove(child:, parent:, reason:, by:, now:)
      reason = reason.to_s.strip
      raise Refused.new("Write why you're removing this parent.", field: :reason) if reason.empty?
      raise Refused.new("Keep the reason under #{ParentRemoval::NOTE_MAX} characters.", field: :reason) if reason.length > ParentRemoval::NOTE_MAX

      child.with_lock do
        link = GuardianLink.find_by(parent_id: parent.id, learner_id: child.id)
        raise Refused, "#{parent.name} isn't a parent of #{child.name}." unless link

        # A child must keep at least one parent who can act for them. A parent on a shut account
        # can't, so it doesn't count (Identity::Access), or closing one parent's account and then
        # removing the other would leave the child with nobody. Checked under the child's lock, so
        # two staff can't remove both at once.
        others = child.guardian_links.where.not(parent_id: parent.id).where.not(parent_id: Identity::Access.shut.select(:id))
        raise Refused, "A child must keep at least one parent, so this one can't be removed." unless others.exists?

        link.destroy!
        ParentRemoval.create!(learner: child, parent: parent, staff: by, note: reason, created_at: now)
      end
      # Their places in line for the child are given up as a parent ParentLinks removes gives theirs
      # up (no place given to them and charged later, none hard-deleted). Outside the child's lock,
      # because it takes each coach's lock and nothing may hold the child's lock and a coach's at once.
      ParentLinks.leave_lines(parent, child, now)
      Notify.record(user: parent, kind: "parent_removed", data: { learner_name: child.name, parent_name: "HiCoach" })
      parent
    end
  end
end
