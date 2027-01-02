# The made-up reviews, favourites and coach tags of the made-up v1. Nobody here is real.
module V1Database
  stamps = ->(at) { { created_at: at, updated_at: at } }
  review = lambda do |name, person, coach_name, rating, words, at, **more|
    { id: id("review-#{name}"), author_id: id(person), reviewable_type: "Coach", reviewable_id: id("coach-#{coach_name}"), rating:, comment: words }
      .merge(stamps.(at)).merge(more)
  end
  add "reviews", [
    # Lisa rated Daniel twice: the one she changed last is kept.
    review.call(:lisa_first, :lisa, :daniel, 2, "Late twice.", Time.utc(2026, 5, 1)),
    review.call(:lisa_again, :lisa, :daniel, 5, " Patient with my kids. ", Time.utc(2026, 9, 1)),
    review.call(:long, :tom, :daniel, 4, "Good drills. " * 80, Time.utc(2026, 8, 1)),
    review.call(:no_words, :lisa, :maya, 3, "", Time.utc(2026, 8, 2)),
    # Left out.
    review.call(:no_stars, :maya, :daniel, nil, "Great", Time.utc(2026, 8, 3)),
    review.call(:own, :daniel, :daniel, 5, "The best coach", Time.utc(2026, 8, 4)),
    review.call(:closed, :closed, :daniel, 1, "Bye", Time.utc(2026, 8, 5)),
    review.call(:gone_coach, :lisa, :gone, 5, "Great", Time.utc(2026, 8, 6))
  ]

  favourite = ->(name, person, coach_name, at) { { id: id("favourite-#{name}"), user_id: id(person), favoritable_type: "Coach", favoritable_id: id("coach-#{coach_name}") }.merge(stamps.(at)) }
  add "favorites", [
    favourite.call(:lisa_daniel, :lisa, :daniel, Time.utc(2026, 1, 1)),
    favourite.call(:lisa_daniel_twice, :lisa, :daniel, Time.utc(2026, 2, 1)),
    favourite.call(:lisa_maya, :lisa, :maya, Time.utc(2026, 3, 1)),
    favourite.call(:closed, :closed, :daniel, Time.utc(2026, 3, 1)),
    favourite.call(:tom_deleted, :lisa, :tom_deleted, Time.utc(2026, 3, 1))
  ]

  at = Time.utc(2025, 1, 1)
  add "categories", [ "Balls Provided", "Kid-Friendly", "Trial Class" ].map { { id: id("category-#{_1}"), name: _1 }.merge(stamps.(at)) }
  tag = ->(name, coach_name, category) { { id: id("tag-#{name}"), category_id: id("category-#{category}"), categorizable_type: "Coach", categorizable_id: id("coach-#{coach_name}") }.merge(stamps.(at)) }
  add "categorizations", [
    tag.call(:daniel_kids, :daniel, "Kid-Friendly"), tag.call(:daniel_balls, :daniel, "Balls Provided"), tag.call(:daniel_balls_twice, :daniel, "Balls Provided"),
    tag.call(:daniel_trial, :daniel, "Trial Class"), tag.call(:maya_no_such_tag, :maya, "Gone"), tag.call(:tom_deleted, :tom_deleted, "Kid-Friendly")
  ]

  experience = ->(name, coach_name, kind, words, at) { { id: id("experience-#{name}"), experienceable_type: "Coach", experienceable_id: id("coach-#{coach_name}"), resource: kind, description: words }.merge(stamps.(at)) }
  add "experiences", [
    # Daniel has a bio, two playing texts and a long coaching text.
    experience.call(:daniel_squad, :daniel, "playing", " School squad captain, 2012. ", Time.utc(2025, 7, 2)),
    experience.call(:daniel_juniors, :daniel, "playing", "National juniors, 2009.", Time.utc(2025, 7, 1)),
    experience.call(:daniel_long, :daniel, "coaching", "Coached at a club. " * 300, Time.utc(2025, 7, 1)),
    # Maya has no bio, and a kind v2 doesn't know.
    experience.call(:maya_coaching, :maya, "Coaching", "Ten years with beginners.", Time.utc(2025, 7, 1)),
    experience.call(:maya_other, :maya, "2", "Umpire at club level.", Time.utc(2025, 7, 1)),
    experience.call(:priya, :priya, "coaching", "Juniors, since 2018.", Time.utc(2025, 7, 1)),
    # Left out.
    experience.call(:maya_empty, :maya, "playing", "  ", Time.utc(2025, 7, 1)),
    experience.call(:tom_deleted, :tom_deleted, "playing", "Gone.", Time.utc(2025, 7, 1))
  ]
  add "achievements", [ :daniel_ten, :daniel_deleted ].map { { id: id("bullet-#{_1}"), lesson_package_id: id("package-#{_1}"), description: "Video of your serve" }.merge(stamps.(at)) }
end
