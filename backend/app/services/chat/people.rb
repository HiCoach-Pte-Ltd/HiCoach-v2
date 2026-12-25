module Chat
  # Who a coach may start a chat with (spec, "Chat, 8 Dec 2026"): the people who book and pay, with a
  # lesson, a lesson link, a class place or credit with this coach. Every one of them has signed in: a login is only made by signing in.
  class People
    def initialize(coach_profile)
      @coach = coach_profile
    end

    def ids
      @ids ||= (booked_ids + CreditBatch.where(coach_profile: @coach).distinct.pluck(:payer_id)).uniq - [ @coach.user_id ]
    end

    # Without those who only have credit: the people who see the coach's own WhatsApp number (spec, "Who sees a
    # coach's number").
    def booked_ids
      @booked_ids ||= (
        @coach.coach_students.booked.pluck(:payer_id) +
        Lesson.where(coach_profile: @coach).where.not(payer_id: nil).distinct.pluck(:payer_id) +
        @coach.lesson_links.where.not(claimed_by_id: nil).pluck(:claimed_by_id) +
        GroupClassPlace.joins(:group_class).where(group_classes: { coach_profile_id: @coach.id }).distinct.pluck(:payer_id)
      ).uniq - [ @coach.user_id ]
    end

    def include?(user) = ids.include?(user.id)
    def booked?(user) = booked_ids.include?(user.id)

    # The first names of the children this person pays for with the coach, without one another parent removed them
    # from (Children.acting); empty for someone who only has lessons themselves.
    def child_names(person_id) = children.fetch(person_id, [])

    # "Parent of Chloe", "Parent of Chloe and Ethan", or nil.
    def line(person_id)
      names = child_names(person_id)
      "Parent of #{names.to_sentence(last_word_connector: ' and ')}" if names.any?
    end

    private

    # { person id => the first names of the children they pay for }, from the coach's students and
    # from the lessons themselves (a lesson whose learner isn't the one who pays).
    def children
      @children ||= begin
        listed = @coach.coach_students.includes(:learner).reject { _1.learner.user_id == _1.payer_id }
        taught = Lesson.where(coach_profile: @coach).where.not(payer_id: nil).joins(:learner)
                       .where("learners.user_id IS DISTINCT FROM lessons.payer_id").select(:payer_id, :learner_id).distinct.includes(:learner)
        ::Children.acting([ *listed, *taught ]).group_by(&:payer_id)
                  .transform_values { |pairs| pairs.map { Copy.first_name(_1.learner.name) }.uniq.sort }
      end
    end
  end
end
