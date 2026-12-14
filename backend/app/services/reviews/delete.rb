module Reviews
  # Deletes the login's review of a coach. Sent again, or with no review there, it does nothing. The
  # coach's notice of it stays as it was said. Whether one was deleted: true or false.
  module Delete
    def self.call(author:, coach:)
      Review.where(author_id: author.id, coach_profile_id: coach.id).delete_all.positive?
    end
  end
end
