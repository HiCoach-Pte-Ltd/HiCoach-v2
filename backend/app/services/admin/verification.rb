module Admin
  # The verified badge (spec, Decided by Joshua 9 Dec 2026): staff give it on their own judgement, with
  # a short note of what they checked, and take it away with a reason. Each is recorded
  # (CoachVerification); coach_profiles.verified_at holds the badge now.
  class Verification
    def initialize(coach_profile, by:, now: Time.current)
      @coach = coach_profile
      @by = by
      @now = now
    end

    def give!(note)
      raise Refused, "#{name} is already verified." if @coach.verified?

      record!("given", note, "Write what you checked, for example \"Saw ID and coaching certificate\".") { @coach.update!(verified_at: @now) }
    end

    def take_away!(note)
      raise Refused, "#{name} isn't verified." unless @coach.verified?

      record!("taken_away", note, "Write why the badge is taken away.") { @coach.update!(verified_at: nil) }
    end

    private

    def record!(action, note, missing)
      note = note.to_s.strip
      raise Refused, missing if note.empty?
      raise Refused, "Keep the note under #{CoachVerification::NOTE_MAX} characters." if note.length > CoachVerification::NOTE_MAX

      CoachLock.with(@coach) do
        yield
        @coach.verifications.create!(staff: @by, action: action, note: note, created_at: @now)
      end
    end

    def name = @coach.user.name
  end
end
