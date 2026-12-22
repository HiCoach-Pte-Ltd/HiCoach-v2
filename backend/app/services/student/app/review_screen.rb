module Student
  module App
    # Rating a coach in the app (slice 11, piece 6a): hicoach.app's page (ReviewPage) as JSON, and every
    # review of the coach that shows (ReviewsPage), 20 a page. Every sentence is written in those pages;
    # the app shows them as given and works out no rule of its own.
    module ReviewScreen
      # The rate screen. refusal: why the login can't rate the coach yet, with the way to book, while there
      # is no review to change (as hicoach.app's page shows it); else nil. review: the login's own, or nil.
      def self.call(page)
        review = page.review
        { title: page.title, coach: coach(page),
          allowed: page.allowed?,
          refusal: ({ line: page.refusal, book_label: ReviewPage::BOOK_LABEL, booking: page.coach.slug } unless review || page.allowed?),
          review: review && { stars: review.stars, words: review.words, anonymous: review.anonymous, written_line: page.written_line },
          stars_legend: ReviewPage::STARS_LEGEND,
          star_choices: page.star_choices.map { |value, spoken| { value: value, spoken: spoken } },
          words_label: ReviewPage::WORDS_LABEL, words_hint: ReviewPage::WORDS_HINT, words_max: page.words_max,
          anonymous_label: ReviewPage::ANONYMOUS_LABEL, anonymous_hint: page.anonymous_hint,
          save_label: ReviewPage::SAVE_LABEL, delete_label: ReviewPage::DELETE_LABEL,
          delete_question: ReviewPage::DELETE_QUESTION, delete_line: ReviewPage::DELETE_LINE }
      end

      # One page of the coach's reviews: the rating and the reviews as the booking screen has them
      # (Booking.reviews), and next_page for "Older reviews", nil on the last.
      def self.all(page)
        { heading: page.heading, coach: coach(page), **Booking.reviews(page),
          page: page.page, next_page: page.next_page, older_label: ReviewsPage::OLDER_LABEL }
      end

      def self.coach(page)
        coach = page.coach
        { slug: coach.slug, name: coach.user.name, first_name: Copy.first_name(coach.user.name), photo_url: page.coach_photo_url }
      end
      private_class_method :coach
    end
  end
end
