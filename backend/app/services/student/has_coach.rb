module Student
  # Whether a login already has a coach (slice 11, gap choice 3, "Who counts as invited"; spec, "Find a coach,
  # 14 Dec 2026"). Someone with a coach was invited by one, so Home doesn't offer them other coaches; Find a
  # coach stays under Account. Someone with none sees "Find a coach" on Home.
  #
  # Having a coach is having any of these with any coach, now or before, theirs or a child's (Family): a lesson
  # (a request waiting for the coach is one), a weekly lesson or weekly request, a lesson link or package link
  # sent to them or claimed by them, a class place (a weekly class's member has one each week) or a place on a
  # class's waiting list, credit, a chat, or a row in a coach's Students. A cancelled or declined lesson still
  # counts: the coach is theirs, and they came to HiCoach through them.
  #
  # A coach who is gone (HiCoach removed them, or they closed their account) no longer counts, once no credit and
  # no lesson to come with them is left (Recommended: Claude's choice, 23 Dec 2026). A coach whose account is only
  # switched off still does: it can be switched on again.
  module HasCoach
    def self.call(user)
      gone = coaches_gone.select(:id)
      ways(user, Family.child_ids(user)).any? { |way| way.call.where.not(coach_profile_id: gone).exists? } || unfinished?(user)
    end

    # The coaches they had who are gone.
    def self.gone(user)
      ids = ways(user, Family.child_ids(user)).flat_map { |way| way.call.distinct.pluck(:coach_profile_id) }
      coaches_gone.where(id: ids).includes(:user).to_a
    end

    def self.coaches_gone = CoachProfile.where(user_id: Identity::Access.closed).or(CoachProfile.where.not(removed_at: nil))

    def self.unfinished?(user)
      now = Time.current
      Credits.open_batches_with_all_coaches(payer_id: user.id, now: now).any? ||
        Family.lessons(user).where(status: Lesson::OPEN_STATUSES).exists?([ "ends_at > ?", now ])
    end

    # Each way as a query of rows with a coach_profile_id, cheapest to answer first; built only when asked, so the
    # first that exists answers and the rest cost nothing. The children are read once, for every way.
    def self.ways(user, kids)
      mine = ->(model) { model.where(payer_id: user.id).or(model.where(learner_id: kids)) }
      [ -> { mine.(CoachStudent) },
        -> { mine.(Lesson) },
        -> { mine.(RecurringSeries) },
        -> { CreditBatch.where(payer_id: user.id) },
        -> { Conversation.where(person_id: user.id) },
        -> { LessonLink.where(claimed_by_id: user.id) },
        # Not a link they made for themself on a coach's booking page (PackageLinks::Offered): nobody invited them.
        -> { PackageLink.where(payer_id: user.id, from_booking_page: false).or(PackageLink.where(claimed_by_id: user.id)) },
        -> { GroupClass.where(id: mine.(GroupClassPlace).select(:group_class_id)) },
        -> { GroupClass.where(id: mine.(GroupClassWait).select(:group_class_id)) } ]
    end

    private_class_method :coaches_gone, :unfinished?, :ways
  end
end
