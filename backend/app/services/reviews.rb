# Reviews of coaches (spec, "Find a coach, 14 Dec 2026"; slice 11, plan
# docs/superpowers/plans/2026-12-14-slice-11-find-a-coach.md, piece 4): who may write one (Allowed),
# making or changing it (Write) and deleting it (Delete). Nothing shows them to anyone else yet (piece 5).
module Reviews
  # "1 star", "5 stars".
  def self.stars(count) = "#{count} #{count.to_i == 1 ? 'star' : 'stars'}"

  # Why the login can't rate this coach yet (Recommended: Claude's choice, 14 Dec 2026; the plan says
  # "with him", and the spec has no word for a coach's pronoun, so the name is said again).
  def self.not_yet(coach)
    first = Copy.first_name(coach.user.name)
    "You can rate #{first} once a lesson with #{first} has been taught."
  end
end
