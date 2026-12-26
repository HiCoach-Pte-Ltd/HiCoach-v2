module Coach
  # The coach's settings and the choices for each (spec, "Coach set-up, 7 Dec 2026"): the cancellation
  # window, minimum booking notice, travel time, weather step, how many times a reschedule request can
  # offer, distance surcharges, the coach tags, and whether students can ask for a custom time (spec,
  # "A custom time, 11 Dec 2026"; on to start with), whether they are in Find a coach, and what they say about themselves. Lessons and series already booked keep the window
  # and weather step they were booked with (CoachProfile#booked_settings).
  #
  # Travel time and minimum notice shape the times students can book, from the student booking page
  # (slice 7); the coach's own pickers don't use them. Distance surcharges are saved here; no price
  # includes them yet. Where the coach's trips start is picked from Google's suggestions, like a
  # lesson's place, so the distance to a lesson can be measured from it.
  class Settings
    FIELDS = %w[cancellation_window_hours cancellation_night_before minimum_notice_hours travel_minutes weather_step_minutes
                reschedule_times_limit trips_start_from surcharge_tiers surcharge_when_no_trip tags custom_times
                confirm_same_time_accept in_find_a_coach about].freeze

    # The message for a setting the model refuses, by the attribute it names.
    REFUSALS = {
      cancellation_window_hours: "Pick one of the cancellation windows.",
      cancellation_night_before_minute: "Pick one of the cancellation windows.",
      minimum_notice_hours: "Pick one of the notice choices.",
      travel_minutes: "Pick one of the travel times.",
      weather_step_minutes: "Pick one of the weather steps.",
      reschedule_times_limit: "Pick one of the reschedule choices.",
      trips_start_from: "Keep the address to #{CoachProfile::TRIPS_START_FROM_LENGTH} characters.",
      surcharge_tiers: "Use up to #{CoachProfile::MAX_SURCHARGE_TIERS} distances in whole km, each a different distance, " \
                       "with a whole-dollar amount from S$1 to S$500.",
      surcharge_when_no_trip: "Choose whether the distance charge applies when no trip happens.",
      custom_times: "Choose whether students can ask for a custom time.",
      tags: "Pick from the tags shown.",
      confirm_same_time_accept: "Choose whether to be asked before accepting one of several requests for the same time.",
      in_find_a_coach: "Choose whether to show in Find a coach."
    }.freeze

    def initialize(coach_profile)
      @coach = coach_profile
    end

    # While a coach has 5 or more penalty points, and under "Where your trips start" (slice 11, piece 10; spec,
    # "Find a coach, 14 Dec 2026").
    HIDDEN_LINE = "You're hidden from Find a coach until you have fewer than 5 penalty points. Your students can still book you.".freeze
    TRIPS_START_LINE = "Find a coach shows students how far this is from their area. They never see the place.".freeze

    # rating_line: the coach's rating ("4.8 (12 reviews)", "No reviews yet"), under Settings' Reviews row.
    # get_checked: how to get the badge (GetChecked), nil once verified. id_check: the row to send a picture of the ID
    # (IdPictures#row), or nil.
    # find_coach: hidden_line (HIDDEN_LINE while the points hide them; nil when they switched
    # themselves off, as fewer points would not bring them back) and trips_start_line.
    def call
      { settings: settings, choices: choices, lines: lines, response_time: Chat::ResponseTime.new(@coach).line,
        rating_line: Reviews::Rating.for(@coach).line, get_checked: GetChecked.for(@coach), id_check: IdPictures.new(@coach).row,
        about_max: CoachProfile::BIO_LENGTH,
        find_coach: { hidden_line: (HIDDEN_LINE if @coach.in_find_a_coach && @coach.hidden_from_search?(Time.current)), trips_start_line: TRIPS_START_LINE } }
    end

    # Changes the settings sent (any of FIELDS; the rest stay). Returns call.
    def update!(params)
      @coach.assign_attributes(attributes_from(params))
      unless @coach.save
        attribute = @coach.errors.attribute_names.first
        about_line = about_too_long if attribute == :bio
        @coach.restore_attributes
        refuse(about_line || REFUSALS.fetch(attribute, REFUSALS[:tags]))
      end
      call
    end

    private

    def settings
      c = @coach
      { cancellation_window_hours: (c.cancellation_window_hours unless c.cancellation_night_before_minute),
        cancellation_night_before: (hh_mm(c.cancellation_night_before_minute) if c.cancellation_night_before_minute),
        minimum_notice_hours: c.minimum_notice_hours,
        travel_minutes: c.travel_minutes,
        weather_step_minutes: c.weather_step_minutes,
        reschedule_times_limit: c.reschedule_times_limit,
        trips_start_from: c.trips_start_from,
        trips_start_place_id: c.trips_start_place_id,
        trips_start_address: c.trips_start_place&.address,
        surcharge_tiers: c.surcharge_tiers.map { { km: _1["km"], dollars: _1["cents"] / 100 } },
        surcharge_when_no_trip: c.surcharge_when_no_trip,
        custom_times: c.custom_times,
        tags: CoachProfile::TAGS.keys & c.tags,
        confirm_same_time_accept: c.confirm_same_time_accept,
        in_find_a_coach: c.in_find_a_coach,
        about: c.bio.presence }
    end

    def choices
      { cancellation: CoachProfile::CANCELLATION_HOURS.map { { hours: _1, night_before: nil, label: "#{_1} hours before" } } +
          CoachProfile::NIGHT_BEFORE_MINUTES.map { { hours: nil, night_before: hh_mm(_1), label: "#{CancellationWindow.clock(_1)} the night before" } },
        minimum_notice: CoachProfile::MINIMUM_NOTICE_HOURS.map { { hours: _1, label: _1.zero? ? "None" : hours(_1) } },
        travel: CoachProfile::TRAVEL_MINUTES.map { { minutes: _1, label: _1.zero? ? "None" : "#{_1} minutes" } },
        weather_step: WeatherReport::STEPS.map { { minutes: _1, label: step_label(_1) } },
        reschedule_times: [ { limit: nil, label: "No limit" } ] +
          CoachProfile::RESCHEDULE_TIMES_LIMITS.map { { limit: _1, label: reschedule_label(_1) } },
        tags: CoachProfile::TAGS.map { |tag, label| { tag: tag, label: label } } }
    end

    def lines
      c = @coach
      { cancellation: "Students can cancel free until #{window_phrase}. Lessons already booked keep the window they were booked with.",
        minimum_notice: if c.minimum_notice_hours.zero?
                          "Students can book any open time, even one that starts within the hour."
                        else
                          "Students can't book a lesson that starts within #{hours(c.minimum_notice_hours)}."
                        end,
        travel: if c.travel_minutes.zero?
                  "Students can book lessons back to back."
                else
                  "Students can't book the #{c.travel_minutes} minutes before or after a lesson, so you have time to travel."
                end,
        weather_step: weather_step_line,
        reschedule_times: reschedule_line,
        surcharges: surcharges_line,
        custom_times: if c.custom_times
                        "Students can ask for a time of their own, even outside your weekly hours. You accept or decline it."
                      else
                        "Students pick from the times in your weekly hours."
                      end,
        confirm_same_time_accept: if c.confirm_same_time_accept
                                    "When students ask for the same time, you're asked before accepting one, because the others are declined."
                                  else
                                    "When students ask for the same time, Accept answers at once and declines the others."
                                  end,
        in_find_a_coach: if c.in_find_a_coach
                           "Students who don't know you yet can find you and your open group classes."
                         else
                           "You're not in Find a coach. Anyone with your link can still book you."
                         end }
    end

    def window_phrase
      if @coach.cancellation_night_before_minute
        "#{CancellationWindow.clock(@coach.cancellation_night_before_minute)} the night before a lesson"
      else
        "#{@coach.cancellation_window_hours} hours before a lesson"
      end
    end

    # The weather choice: a step that time played rounds up to, or the whole lesson (spec, 7 Dec 2026).
    def weather_step_line
      step = @coach.weather_step_minutes
      rule = if step == WeatherReport::WHOLE_LESSON
               "the whole lesson counts as played, however early it stops"
      else
               "time played rounds up to the next #{step == 60 ? 'hour' : "#{step} minutes"}"
      end
      "If weather stops a lesson, #{rule}. Lessons already booked keep their choice."
    end

    def step_label(step)
      case step
      when WeatherReport::WHOLE_LESSON then "Whole lesson"
      when 60 then "1 hour"
      else "#{step} minutes"
      end
    end

    def reschedule_line
      case @coach.reschedule_times_limit
      when nil then "A student asking to move a lesson can offer as many times as they like."
      when 0 then "Students can't ask to move a lesson; they can still cancel. You can still offer them a new time."
      when 1 then "A student asking to move a lesson offers one new time."
      else "A student asking to move a lesson can offer up to #{@coach.reschedule_times_limit} times."
      end
    end

    def reschedule_label(limit)
      case limit
      when 0 then "No reschedules"
      when 1 then "1 time"
      else "#{limit} times"
      end
    end

    def hours(count) = count == 1 ? "1 hour" : "#{count} hours"

    def hh_mm(minute) = format("%02d:%02d", minute / 60, minute % 60)

    # The model attributes for the settings sent; a value that can't be read is refused here.
    def attributes_from(params)
      sent = FIELDS.select { params.key?(_1) }
      sent.each_with_object({}) do |field, attributes|
        value = params[field]
        case field
        when "cancellation_window_hours"
          attributes[:cancellation_window_hours] = whole(value, field)
          attributes[:cancellation_night_before_minute] = nil
        when "cancellation_night_before"
          attributes[:cancellation_night_before_minute] = minute_of(value)
        when "minimum_notice_hours", "travel_minutes", "weather_step_minutes"
          attributes[field.to_sym] = whole(value, field)
        when "reschedule_times_limit"
          attributes[:reschedule_times_limit] = value.nil? ? nil : whole(value, field)
        when "trips_start_from"
          attributes.merge!(trips_start(value, params["trips_start_place_id"]))
        when "surcharge_tiers"
          attributes[:surcharge_tiers] = tiers(value)
        when "surcharge_when_no_trip"
          refuse(REFUSALS[:surcharge_when_no_trip]) unless [ true, false ].include?(value)
          attributes[:surcharge_when_no_trip] = value
        when "custom_times"
          refuse(REFUSALS[:custom_times]) unless [ true, false ].include?(value)
          attributes[:custom_times] = value
        when "confirm_same_time_accept"
          refuse(REFUSALS[:confirm_same_time_accept]) unless [ true, false ].include?(value)
          attributes[:confirm_same_time_accept] = value
        when "in_find_a_coach"
          refuse(REFUSALS[:in_find_a_coach]) unless [ true, false ].include?(value)
          attributes[:in_find_a_coach] = value
        when "about"
          attributes[:bio] = about(value)
        when "tags"
          refuse(REFUSALS[:tags]) unless value.is_a?(Array) && value.all?(String)
          attributes[:tags] = value
        end
      end
    end

    # "About you": the words as typed, without the spaces around them; nil when nothing is left. The word filter
    # reads them as it reads a review (Reviews::Write).
    def about(value)
      refuse("Type a few words about yourself, or leave it empty.") unless value.nil? || value.is_a?(String)
      words = value&.delete("\u0000")&.gsub("\r\n", "\n")&.strip.presence
      BlockedWords.check!(words, code: "invalid_setting")
      words
    end

    def about_too_long
      "Keep About you to #{number(CoachProfile::BIO_LENGTH)} characters. This has #{number(@coach.bio.length)}."
    end

    def number(count) = ActiveSupport::NumberHelper.number_to_delimited(count)

    # What the distance charges do, and what is still missing before they do anything.
    def surcharges_line
      c = @coach
      if c.surcharge_tiers.empty? then "You have set none, so no distance charge is added."
      elsif c.trips_start_place.nil?
        "No distance charge is added yet: pick where your trips start from the suggestions, so the distance can be measured."
      else
        "Added to the price of a new lesson, whether you or the student picks the place, by the driving distance on " \
          "Google Maps from where your trips start. Lessons already booked keep the charge they were booked with."
      end
    end

    # Where the coach's trips start: the words and, sent with them as trips_start_place_id, the saved
    # place they were picked as. While place search works a new start must be picked, not only typed
    # (as for a lesson's place: the distance is measured from its position); the same words keep the
    # place they had. Blank words clear both.
    def trips_start(value, place_id)
      words = value.to_s.squish.presence
      return { trips_start_from: nil, trips_start_place: nil } unless words

      id = place_id.to_s.presence
      place = id && Place.find_by(id: id)
      same = words == @coach.trips_start_from
      place ||= @coach.trips_start_place if id.nil? && same
      if (id && place.nil?) || (place.nil? && !same && Places.working?)
        raise ::Requests::Refused.new("place_pick", Copy.refusal("place_pick"))
      end

      { trips_start_from: words, trips_start_place: place }
    end

    def whole(value, field)
      number = value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
      number || refuse(REFUSALS.fetch(field.to_sym))
    end

    # "20:00" -> 1200; it must be one of the night-before choices (the model checks which).
    def minute_of(value)
      match = /\A(\d{2}):(\d{2})\z/.match(value.to_s)
      refuse(REFUSALS[:cancellation_night_before_minute]) unless match

      match[1].to_i * 60 + match[2].to_i
    end

    # [{km, dollars}] -> [{"km", "cents"}], nearest first. Whole numbers only; the model checks the rest.
    def tiers(value)
      refuse(REFUSALS[:surcharge_tiers]) unless value.is_a?(Array)
      value.map do |tier|
        tier = tier.to_unsafe_h if tier.respond_to?(:to_unsafe_h)
        refuse(REFUSALS[:surcharge_tiers]) unless tier.is_a?(Hash) && tier["km"].is_a?(Integer) && tier["dollars"].is_a?(Integer)

        { "km" => tier["km"], "cents" => tier["dollars"] * 100 }
      end.sort_by { _1["km"] }
    end

    def refuse(message)
      raise ::Requests::Refused.new("invalid_setting", message)
    end
  end
end
