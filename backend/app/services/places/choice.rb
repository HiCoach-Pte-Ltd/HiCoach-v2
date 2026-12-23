module Places
  # The place a form sent, beside its words (location_name): place_id, the saved place those words
  # were picked as, and location_detail, the optional "Court or meeting point" line. While place
  # search works a place must be picked, not only typed (Decided, 8 Dec 2026): the distance
  # surcharge is worked out from its position. While it doesn't (no key, or Google can't be reached),
  # a typed place is taken as before.
  module Choice
    DETAIL_MAX = 60
    DETAIL_LABEL = "Court or meeting point (optional)".freeze

    # named: does the form have a place at all? pick_needed: false when the place isn't changing.
    # Raises Requests::Refused (422): place_pick, text_too_long.
    def self.read(params, named:, pick_needed: true)
      return { place: nil, location_detail: nil } unless named

      detail = (params[:location_detail].squish.presence if params[:location_detail].is_a?(String))
      refuse("text_too_long") if detail && detail.length > DETAIL_MAX
      id = params[:place_id].to_s.presence
      place = id && Place.find_by(id: id)
      refuse("place_pick") if (id && place.nil?) || (pick_needed && place.nil? && Places.working?)
      { place: place, location_detail: detail }
    end

    def self.refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
    private_class_method :refuse
  end
end
