# One chat between a coach and a person: the student, or the parent who books and pays for a child
# (spec, "Chat, 8 Dec 2026"). There is one for each coach and person, whatever the number of lessons;
# the unique index keeps it so.
class Conversation < ApplicationRecord
  # A student's message with no reply from the coach for this long puts the chat on the admin
  # panel's "not answering" list.
  NOT_ANSWERED_AFTER = 24.hours

  belongs_to :coach_profile
  belongs_to :person, class_name: "User"
  has_many :messages, dependent: :delete_all
  has_many :reports, class_name: "ChatReport", dependent: :delete_all

  # The chats whose student has waited too long: waiting_since is the student's first message the
  # coach hasn't answered. A message from HiCoach staff doesn't clear it.
  scope :not_answered, ->(now) { where(waiting_since: ..(now - NOT_ANSWERED_AFTER)) }

  # The chats a person can open: the ones whose coach's account isn't switched off (Identity::Access).
  # A coach who closed their own account leaves theirs to be read.
  scope :coach_on, -> { where.not(coach_profile_id: CoachProfile.where(user_id: Identity::Access.chats_hidden.select(:id)).select(:id)) }

  # A block by either side stops both from sending (spec, "Chat, 8 Dec 2026").
  def blocked? = blocked_by_coach_at.present? || blocked_by_person_at.present?

  # How a block looks from one side, "coach" or "student": "by_you" (they blocked, and can unblock),
  # "by_them", or nil when nobody has.
  def blocked_for(side)
    mine, theirs = side == "coach" ? [ blocked_by_coach_at, blocked_by_person_at ] : [ blocked_by_person_at, blocked_by_coach_at ]
    return "by_you" if mine

    "by_them" if theirs
  end
end
