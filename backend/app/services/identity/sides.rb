module Identity
  # Which sides of the app a login has (spec, "Student screens in the phone app, 11 Dec 2026"): "coach"
  # with a coach profile, "student" when anything here is theirs as a student or parent. A login with
  # neither is asked once which one they are, and BecomeCoach or BecomeStudent keeps the answer.
  # `roles` alone doesn't settle it: asking for a lesson on a coach's booking page adds no role.
  module Sides
    STUDENT_RECORDS = { Learner => :user_id, GuardianLink => :parent_id, Lesson => :payer_id, RecurringSeries => :payer_id,
                        PackageLink => :payer_id, GroupClassMember => :payer_id, GroupClassPlace => :payer_id,
                        GroupClassWait => :payer_id, CreditBatch => :payer_id, Conversation => :person_id }.freeze

    def self.of(user)
      [ ("coach" if user.coach_profile), ("student" if student?(user)) ].compact
    end

    def self.student?(user)
      user.has_role?("student") || user.has_role?("parent") ||
        STUDENT_RECORDS.any? { |model, column| model.exists?(column => user.id) }
    end
  end
end
