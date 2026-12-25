module Coach
  # The coach's booking page address (spec, "Link addresses"): hicoach.app/ plus a readable name the
  # coach can change. The old address keeps forwarding to the new one and is never given to another
  # coach (spec, 7 Dec 2026). Rules (plan ruling, 7 Dec 2026): 3 to 30 lowercase letters, digits and
  # single hyphens, starting and ending with a letter or digit, and not one of the site's own words (this
  # list, the website's pages and the app's own top-level routes; a test keeps all three and the phone app's copy in step).
  class BookingPage
    LENGTH = (3..30)
    # The message a coach sends, before the address. True for a coach new to coaching as for one with students.
    INVITE_WORDS = "you can now book lessons with me on HiCoach. Pick a time here:".freeze
    # A new coach is in Find a coach from the moment they can be booked, which nothing in the set-up said. Only until the
    # Invite step is done: after that the page is opened to add students.
    FIND_COACH_LINE = "Students who don't know you yet can find you in Find a coach too. You can turn that off in Settings.".freeze
    RESERVED = %w[
      l p explore admin api up coach coaches help about terms privacy login logout signin signup sign-in sign-up
      book booking bookings lesson lessons package packages invite student students parent parents assets rails
      cable web www app hicoach support contact pay payments wallet settings account chat card cards home
      unread messages
      get investors roadmap g auth calendar emails webhooks
    ].freeze

    # Is this a good address by the rules above (not whether it is free)?
    def self.usable?(slug) = LENGTH.cover?(slug.length) && CoachProfile::SLUG_FORMAT.match?(slug) && !RESERVED.include?(slug)

    def initialize(coach_profile)
      @coach = coach_profile
    end

    def call
      url = @coach.booking_page_url
      setup = SetupProgress.new(@coach)
      { slug: @coach.slug, url: url, shown: WebAddress.shown(url),
        message: "Hi, #{INVITE_WORDS} #{WebAddress.shown(url)}",
        to_book: setup.to_book,
        find_coach_line: (FIND_COACH_LINE if !setup.invited? && Explore::Listed.shown?(@coach, Time.current)) }
    end

    # Changes the address; the old one is kept. Returns call.
    def change!(slug)
      slug = slug.to_s.strip.downcase
      return call if slug == @coach.slug

      refuse("address_format", "address_ours") if RESERVED.include?(slug)
      refuse("address_format") unless self.class.usable?(slug)
      BlockedWords.check!(slug, code: "address_format")
      CoachLock.with(@coach) do
        mine = @coach.old_slugs.find_by(slug: slug)
        refuse("address_taken") if !mine && (CoachProfile.exists?(slug: slug) || CoachProfileOldSlug.exists?(slug: slug))

        old = @coach.slug
        mine&.destroy!
        @coach.update!(slug: slug)
        @coach.old_slugs.create!(slug: old)
      end
      call
    end

    private

    def refuse(code, words = code)
      raise ::Requests::Refused.new(code, Copy.refusal(words))
    end
  end
end
