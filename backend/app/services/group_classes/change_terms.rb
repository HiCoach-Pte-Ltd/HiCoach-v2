module GroupClasses
  # The coach gives a weekly class another price or another place (Joshua, M222), as they give a weekly
  # lesson another rate (Prices::Change):
  #
  # - A higher price, at any class size, and another place start on a day at least 14 days after the students are told: the
  #   earliest one, or a later one the coach picks (starts_on).
  # - A lower price is for the next class nobody's money is held for yet, and every later one.
  # - A class with a hold keeps its price and its place, also when a planned change is replaced or called off: by then it
  #   can be too late to leave it free. What everyone reads names it (GroupClassSeries#held_lines).
  #
  # Everyone who comes every week, and everyone with a place or in line for a class it changes, is told once
  # (class_terms_changed); a child's other parents are told of another place. Leaving costs nothing more than on any other day: free
  # until the cancellation window of a class. rates and the place are what the coach wants from now on; one that isn't sent
  # stays as it is today. So a change planned before and not started is replaced, and with today's price and place it is
  # called off, and the students are told that too. The same change sent twice tells them once.
  #
  # changed names what the coach changed on the screen ("rates", "place", "starts_on"), with only the class sizes changed in
  # rates. The rest stays as it is by now, planned or not, so an old screen can't undo what another phone saved. Without it
  # (an older app) the change is everything sent.
  #
  # Not for a class a student started: its price holds the distance to the place the student asked for.
  class ChangeTerms
    PLACE = %i[location_name place_id location_detail].freeze
    IS_OFF = "we told you about is off.".freeze

    def self.open?(group_class, now:)
      series = group_class.group_class_series
      series&.status == "active" && series.started_by_id.nil? && group_class.status == "open" && group_class.ends_at > now
    end

    def initialize(group_class, params, now:)
      @series = group_class.group_class_series
      @group_class = group_class
      @params = params
      @changed = Array(params[:changed]) if params.key?(:changed)
      @now = now
    end

    def call
      CoachLock.with(@group_class.coach_profile) do
        refuse("class_over") unless self.class.open?(@group_class.reload, now: @now)
        @series.reload.settle_terms!(@now)
        rates = read_rates if changed?("rates")
        place = read_place if changed?("place")
        higher = rates && higher?(rates)
        kept = planned.reject { |field, _| field == :next_on || changed?(field == :next_rates ? "rates" : "place") }
        later = { **kept, next_rates: higher ? rates.to_h : kept[:next_rates], **(place || {}).transform_keys { :"next_#{_1}" } }.compact
        next if later.any? && !(rates && !higher) && planned.except(:next_on) == later && same_start?

        later[:next_on] = read_day if later.any?

        change(later, lower: (rates unless higher))
      end
      @group_class.reload
    end

    private

    def changed?(what) = @changed.nil? || @changed.include?(what)

    # later: what starts on a day of its own. lower: rates that start at once.
    def change(later, lower:)
      return if later.empty? && lower.nil? && planned.empty?

      before = @series.rates
      was = planned
      off = was[:next_on]
      @series.update!(next_on: nil, next_rates: nil, next_location_name: nil, next_place_id: nil, next_location_detail: nil,
                      **later, **(lower ? { rates: lower.to_h } : {}))
      made = weeks
      changed = made.reject { money_held?(_1) }.select { set(_1) }
      if lower
        from = made.find { @series.price_words(_1.rates) == @series.price_words(lower.to_h) }&.starts_at || @series.next_unmade_week(@now)
        from = from&.in_time_zone&.to_date
      end
      first = [ (@series.first_class_from(off) if off), from, (@series.first_class_from(@series.next_on) if @series.next_on) ].compact.min
      payers = tell(lines(off, before, from), changed, first, called_off: from.nil? && @series.next_on.nil?)
      tell_other_parents(was, made, payers)
    end

    # The weeks made already. Those made later take the class's own (ExtendWeekly).
    def weeks = @series.coming_weeks(@now)

    # Whether the week changes.
    def set(week)
      week.assign_attributes(@series.terms_on(week.starts_at.in_time_zone.to_date))
      week.changed?.tap { week.save! }
    end

    def money_held?(week)
      CardPayment.open.joins(:group_class_place).exists?(group_class_places: { group_class_id: week.id }) || week.places.late.exists?
    end

    # What everyone reads. lower_from: the first class at a lower price, or nil.
    def lines(off, before, lower_from)
      new = [ (@series.price_line(lower_from, @series.rates, before) if lower_from), @series.change_line ].compact
      new = [ "Nothing changes: the price and the place stay as they are." ] if new.empty?
      [ (off_line(off) if off), *new, *@series.held_lines(weeks, but: true) { |date| before if lower_from && date < lower_from } ].compact
    end

    # Once each, whoever pays, however many children they have in it. first: the day of the first class it changes; someone
    # who has left by then isn't told.
    def tell(lines, changed, first, called_off:)
      members = @series.members.confirmed.includes(:payer).select { first.nil? || _1.there_on?(first) }
      places = GroupClassPlace.confirmed.where(group_class: changed).includes(:payer).to_a
      waits = GroupClassWait.where(group_class: changed, status: "waiting").includes(:payer).to_a
      about = { group_class_id: @group_class.id, title: @series.shown_title, coach_name: @series.coach_profile.user.name,
                lines: lines, next_on: @series.next_on&.iso8601, called_off: called_off }
      (members + places + waits).uniq(&:payer_id).each do |who|
        id = { GroupClassMember => :member_id, GroupClassPlace => :place_id, GroupClassWait => :wait_id }.fetch(who.class)
        Notify.record(user: who.payer, kind: "class_terms_changed", data: about.merge(id => who.id))
      end.map(&:payer)
    end

    # A child's other parents hear of another place (OtherParents), and of one they were told of that is off, but never of a
    # price. was: what was planned before. made: the weeks made already, as they are now.
    def tell_other_parents(was, made, payers)
      # From its first class: the earliest day the change can start moves on every day.
      place = ->(plan) { [ @series.first_class_from(plan[:next_on]), *plan.values_at(*PLACE.map { :"next_#{_1}" }) ] if plan[:next_location_name] }
      return if place.(was) == place.(planned)

      off = was[:next_on] if place.(was)
      first = [ off, (@series.next_on if place.(planned)) ].compact.map { @series.first_class_from(_1) }.min
      moved = made.select { |week| PLACE.any? { week.saved_change_to_attribute?(_1) } }
      seats = @series.members.confirmed.select { _1.there_on?(first) } + GroupClassPlace.confirmed.where(group_class: moved).to_a
      rates_on = made.to_h { [ _1.starts_at.in_time_zone.to_date, _1.rates ] }
      lines = [ (off_line(off) if off), @series.place_line || "The place stays as it is.",
                *@series.held_lines(made, but: true) { rates_on[_1] } ].compact
      OtherParents.tell_of_class("place", @group_class, seats.uniq(&:learner_id).map { OtherParents.place(@group_class, learner: _1.learner, payer: _1.payer) },
                                 told: payers, lines: lines, called_off: @series.place_line.nil? || nil)
    end

    def off_line(off) = "The change from #{Copy.day(@series.first_class_from(off))} #{IS_OFF}"

    def planned
      %i[next_on next_rates next_location_name next_place_id next_location_detail].index_with { @series.public_send(_1) }.compact
    end

    # nil when the price stays, at every size the class can run at.
    def read_rates
      return if @params[:rates].blank?

      rates = Rates.read(@params[:rates])
      rates = Rates.new((planned[:next_rates] || @series.rates).merge(rates.to_h)) if @changed
      rates.refuse_unless_set!(from: @series.min_students, up_to: @series.capacity)
      rates unless sizes.all? { rates.for(_1) == @series.rate_card.for(_1) }
    end

    def sizes = @series.min_students..@series.capacity
    def higher?(rates) = sizes.any? { rates.for(_1) > @series.rate_card.for(_1) }

    # nil when the place stays.
    def read_place
      name = @params[:location_name]
      return if name.blank?

      name = name.to_s.strip
      refuse("class_text") if name.length > LessonLinks::Form::PLACE_MAX
      moved = name != @series.location_name
      picked = Places::Choice.read(@params, named: true, pick_needed: moved)
      place = { location_name: name, place_id: picked[:place]&.id, location_detail: picked[:location_detail] }
      place.compact unless place == PLACE.index_with { @series.public_send(_1) }
    end

    # The same change again starts with the class it was planned for, also when that is sooner than the earliest day by now.
    def same_start?
      asked, planned_for = @series.next_class_from(asked_day), planned[:next_on]
      asked == planned_for || (asked_day <= earliest && planned_for < asked)
    end

    def earliest = PriceChange.earliest_rise_on(@now)

    def asked_day
      return planned[:next_on] if !changed?("starts_on") && planned[:next_on]&.>=(earliest)

      @params[:starts_on].blank? ? earliest : Date.iso8601(@params[:starts_on].to_s)
    rescue ArgumentError
      refuse_day
    end

    # The day of the first class it is for, which is the day everyone reads. A week that comes back before it, as when the
    # coach takes a holiday back, keeps the price and place they were told.
    def read_day
      refuse_day if asked_day < earliest

      first = @series.next_class_from(asked_day)
      refuse("class_change_too_late") if @series.last_class_on && first > @series.last_class_on
      first
    end

    def refuse_day = raise(Requests::Refused.new("rise_date", Copy.rise_date(earliest)))

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
