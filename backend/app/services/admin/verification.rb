module Admin
  # The badge (spec, "Decisions of 21 Dec 2026"): staff tick what they checked, with a short note. An ID and a
  # coaching certificate make the coach verified; an ID alone reads "ID checked". It is taken away whole, with a
  # reason. Each step is recorded (CoachVerification); coach_profiles holds the badge now (id_checked_at,
  # verified_at; Coach::Badge says it to students).
  class Verification
    def initialize(coach_profile, by:, now: Time.current)
      @coach = coach_profile
      @by = by
      @now = now
    end

    # id, certificate: what staff ticked. An ID checked before counts. A coach with the old app's mark keeps it with the ID
    # alone, which is enough for their first payout (Payouts::IdFirst). Returns what staff read.
    def give!(note, id:, certificate:)
      record!(note, "Write what you checked, for example \"Saw passport and STA certificate\".") do
        raise Refused, "#{name} is already verified." if @coach.both_checked?
        raise Refused.new("Tick \"ID\". A certificate alone gives no badge.", field: :id) unless id || @coach.id_checked?
        raise Refused.new("Tick \"Coaching certificate\" too. #{name}'s ID is already checked.", field: :certificate) if
          !certificate && @coach.id_checked?

        @coach.update!(id_checked_at: @coach.id_checked_at || @now, verified_at: @coach.verified_at || (@now if certificate))
        certificate ? "given" : "id_checked"
      end
      certificate ? "#{name} is verified." : "#{name}'s ID is checked."
    end

    def take_away!(note)
      record!(note, "Write why the badge is taken away.") do
        raise Refused, "#{name} has no badge." unless @coach.verified? || @coach.id_checked?

        @coach.update!(id_checked_at: nil, verified_at: nil)
        "taken_away"
      end
      "#{name}'s badge is taken away."
    end

    private

    # The block changes the badge and returns the action to record.
    def record!(note, missing)
      note = note.to_s.strip
      raise Refused.new(missing, field: :note) if note.empty?
      raise Refused.new("Keep the note under #{CoachVerification::NOTE_MAX} characters.", field: :note) if note.length > CoachVerification::NOTE_MAX

      CoachLock.with(@coach) do
        @coach.reload
        @coach.verifications.create!(staff: @by, action: yield, note: note, created_at: @now)
      end
    end

    def name = @coach.user.name
  end
end
