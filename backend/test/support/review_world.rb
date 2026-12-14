# Reviews for the tests of what students see (slice 11, piece 5). A review is made straight in the table, as
# who may write one is Reviews::Allowed's and tested there.
module ReviewWorld
  # A review of the coach by a new login with this name, last changed at `at`. Returns the Review.
  def make_review(coach, name: "Ana Lim", stars: 5, words: nil, at: Time.current)
    author = User.create!(name: name, email: "#{SecureRandom.hex(6)}@example.sg", roles: %w[student])
    Review.create!(coach_profile: coach, author: author, stars: stars, words: words, created_at: at, updated_at: at)
  end
end
