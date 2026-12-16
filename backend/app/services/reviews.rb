# Reviews of coaches (spec, "Find a coach, 14 Dec 2026"; slice 11, plan
# docs/superpowers/plans/2026-12-14-slice-11-find-a-coach.md, pieces 4 and 5): who may write one (Allowed),
# making or changing it (Write) and deleting it (Delete); the rating (Rating) and a review as others see it
# (Shown); the coach's report (Report); staff hiding one (Hide), showing it again (Show) and leaving a
# report (Leave).
module Reviews
  REASON_LONG = "Keep the reason to #{ReviewReport::REASON_MAX} characters.".freeze

  # "1 star", "5 stars".
  def self.stars(count) = "#{count} #{count.to_i == 1 ? 'star' : 'stars'}"

  # Why the login can't rate this coach yet (Recommended: Claude's choice, 14 Dec 2026; the plan says
  # "with him", and the spec has no word for a coach's pronoun, so the name is said again).
  def self.not_yet(coach)
    first = Copy.first_name(coach.user.name)
    "You can rate #{first} once a lesson with #{first} has been taught."
  end

  # A reason as typed for a report or a hiding: the spaces around it cut, a line break as one character,
  # and nil when blank. Over 300 characters, or anything but text, is refused (review_reason).
  def self.reason(text)
    return if text.nil?
    raise Requests::Refused.new("review_reason", REASON_LONG) unless text.is_a?(String)

    text = text.delete("\u0000").gsub("\r\n", "\n").strip.presence
    raise Requests::Refused.new("review_reason", REASON_LONG) if text && text.length > ReviewReport::REASON_MAX

    text
  end
end
