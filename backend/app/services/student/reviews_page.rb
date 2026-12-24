module Student
  # Every review of a coach that shows, hicoach.app/daniel-reyes/reviews (spec, "Find a coach, 14 Dec
  # 2026"), open signed out like the booking page: the rating, then the reviews, the last changed first, 20
  # a page with "Older reviews" for the next. Every sentence is written here; the view shows it as given.
  class ReviewsPage
    OLDER_LABEL = "Older reviews".freeze
    BOOK_LABEL = "Book a lesson".freeze
    MAX_PAGE = 10_000

    attr_reader :coach, :page

    # user: who is looking, for what they can report; nil signed out. page: from 1, as the address has it;
    # anything else is the first.
    def initialize(coach, user, page:, now:)
      @coach = coach
      @user = user
      @page = page.to_s.to_i.clamp(1, MAX_PAGE)
      @now = now
    end

    def coach_name = coach.user.name
    def coach_photo_url = coach.photo_link
    def booking_path = "/#{coach.slug}"
    def path = "#{booking_path}/reviews"
    # The browser tab's title; the band's heading is "Reviews", with the coach's photo and name under it.
    def title = "Reviews of #{coach_name}"
    def heading = "Reviews"

    # For the band (web/shared/head): the coach beside the photo, and the way back to the booking page,
    # named as that page's heading is ("Book Daniel Reyes").
    def about = coach_name
    def who_line = nil
    def back_label = "Book #{Copy.first_name(coach_name)}"

    def rating = @rating ||= Reviews::Rating.for(coach)

    def reviews
      @reviews ||= Reviews::Shown.list(coach, now: @now, limit: Reviews::Shown::PER_PAGE, offset: (page - 1) * Reviews::Shown::PER_PAGE)
    end

    def reports = @reports ||= Reports.new(coach, @user)

    # Past the last page (an old link): the page goes back to the first.
    def past_the_end? = page > 1 && reviews.empty?

    # The page "Older reviews" opens; nil on the last.
    def next_page = (page + 1 if rating.count > page * Reviews::Shown::PER_PAGE)
    def older_path = ("#{path}?page=#{next_page}" if next_page)
  end
end
