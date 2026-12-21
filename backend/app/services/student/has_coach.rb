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
  module HasCoach
    def self.call(user)
      kids = Family.child_ids(user)
      ways(user, kids).any? { |way| way.call.exists? }
    end

    # Each way as a query, cheapest to answer first; built only when asked, so the first that exists answers
    # and the rest cost nothing. The children are read once, for every way.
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
        -> { mine.(GroupClassPlace) },
        -> { mine.(GroupClassWait) } ]
    end
  end
end
