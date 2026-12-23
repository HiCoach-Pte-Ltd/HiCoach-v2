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

      link = GuardianLink.find_by(parent_id: parent.id, learner_id: child.id)
      raise Refused, "#{parent.name} isn't a parent of #{child.name}." unless link
      raise Refused, "A child must keep at least one parent, so this one can't be removed." unless child.guardian_links.where.not(parent_id: parent.id).exists?

      GuardianLink.transaction do
        # They come off the waiting lists they are on for the child, as when they leave it themselves.
        GroupClassWait.where(learner_id: child.id, payer_id: parent.id).delete_all
        link.destroy!
        ParentRemoval.create!(learner: child, parent: parent, staff: by, note: reason, created_at: now)
      end
      Notify.record(user: parent, kind: "parent_removed", data: { learner_name: child.name, parent_name: "HiCoach" })
      parent
    end
  end
end
