module LessonLinks
  # The student picks the place for a link that leaves it to them (spec, "Distance surcharges" and
  # "Lesson places from Google Maps, 8 Dec 2026"). It happens before they confirm, so the page shows
  # the price with the coach's distance charge for that place, and the card is held for that price.
  #
  # - For whoever may confirm the link (Confirm), while it is open.
  # - The place comes from a suggestion's ticket (Places::Ticket): Google's id and the name shown.
  # - The charge is worked out with the distances the link was made with (the lesson's own copy).
  #   When Google can't measure the trip the place isn't taken (link_distance_unmeasured): a charge
  #   is never left out without anyone knowing.
  # - Picking again replaces the place and its charge. Nothing is confirmed here.
  class ChoosePlace
    def initialize(link, user, now:, ticket:, session: nil)
      @link = link
      @user = user
      @now = now
      @ticket = ticket
      @session = session
      @coach = link.coach_profile
    end

    # Returns the charge for the place (Surcharges::Quote). Raises Requests::Refused (link_closed,
    # link_other_account, link_place_fixed, place_pick, place_not_found, places_unavailable,
    # link_distance_unmeasured).
    def call
      picked = Places::Ticket.read(@ticket)
      refuse("place_pick") if picked.nil?
      check
      # Google is asked outside the coach's lock: it can take seconds.
      place = Places.pick(picked.google_place_id, session: @session, now: @now)
      quote = Surcharges.quote(@coach, place, tiers: @link.first_lesson.surcharge_tiers, strict: true)
      CoachLock.with(@coach) do
        @link.reload
        check
        @link.waiting_records.each do |record|
          record.update!(location_name: picked.name.first(Form::PLACE_MAX), place: place, **quote.columns)
        end
      end
      quote
    rescue Places::NotFound
      refuse("place_not_found")
    rescue Places::Unavailable
      refuse("places_unavailable")
    rescue Trips::Unavailable
      refuse("link_distance_unmeasured")
    end

    private

    def check
      lesson = @link.first_lesson
      refuse("link_closed") unless Page.open?(@link, lesson, @now)
      refuse("link_other_account") unless Page.for_user?(@link, lesson, @user)
      refuse("link_place_fixed") unless @link.place_chosen_by == "student"
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
