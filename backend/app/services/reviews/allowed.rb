module Reviews
  # Whether a login may rate a coach now (the plan's gap choice 11; spec, "Find a coach, 14 Dec 2026"):
  # once a lesson it paid for with that coach, its own or a child's, has been taught, or a place in a
  # group class of that coach it paid for has ended. "Who pays" is the lesson's or the place's payer, as
  # everywhere (Family): the second parent of a child doesn't rate through a lesson the first booked.
  # "Taught" is as the coach's own numbers count it (Coach::TaughtTime): a lesson that is over and
  # wasn't cancelled or declined. A switched-off login never may (Identity::Access), nor anyone while the
  # coach's own account is switched off, nor a coach about themself.
  module Allowed
    TAUGHT = %w[confirmed completed].freeze

    def self.call(author:, coach:, now:) = coach_ids(author: author, coaches: [ coach ], now: now).any?

    # The ids of the coaches, of these, that the login may rate now: for a page with a card for each.
    def self.coach_ids(author:, coaches:, now:)
      return [] if Identity::Access.refused?(author)

      ids = coaches.select { Identity::Access.bookable?(_1) && _1.user_id != author.id }.map(&:id)
      return [] if ids.empty?

      taught = lessons(author, ids, now).distinct.pluck(:coach_profile_id)
      rest = ids - taught
      rest.empty? ? taught : taught + places(author, rest, now).distinct.pluck("group_classes.coach_profile_id")
    end

    # This lesson has been taught: over, and not cancelled or declined.
    def self.taught?(lesson, now) = TAUGHT.include?(lesson.status) && lesson.ends_at <= now

    def self.lessons(author, coach_ids, now)
      Lesson.where(payer_id: author.id, coach_profile_id: coach_ids, status: TAUGHT).where(ends_at: ..now)
    end

    # A place the author had when the class ended: confirmed, in a class that ran (not cancelled) and the coach came to.
    def self.places(author, coach_ids, now)
      GroupClassPlace.confirmed.not_missed.where(payer_id: author.id).joins(:group_class)
                     .where(group_classes: { coach_profile_id: coach_ids, status: "open", ends_at: ..now })
    end
    private_class_method :lessons, :places
  end
end
