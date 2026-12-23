module Admin
  # Staff adding and removing a coach's penalty points (spec, Decided by Joshua 9 Dec 2026). Each needs
  # a reason; a removed point stays on record. The coach is hidden from search while they have 5 or
  # more, and shows again as soon as they have fewer (CoachProfile#hidden_from_search?).
  class PenaltyPoints
    def initialize(coach_profile, by:, now: Time.current)
      @coach = coach_profile
      @by = by
      @now = now
    end

    # press: the form's own id (AdminFormsHelper#press_field), which becomes the point's: the same form sent twice
    # gives one point.
    def add!(note, press: nil)
      note = checked(note, "Write why the point is added.")
      CoachLock.with(@coach) do
        @coach.penalty_points.find_by(id: press) ||
          @coach.penalty_points.create!(id: press, reason: "added_by_staff", added_by: @by, note: note, given_at: @now)
      end
    end

    def remove!(point, note)
      note = checked(note, "Write why the point is removed.")
      CoachLock.with(@coach) do
        # Read again: another staff member may have removed it since, and their reason stays.
        if point.reload.removed?
          next if point.removed_by == @by && point.removed_note == note # their own second press

          raise Refused, "That point was already removed."
        end

        point.update!(removed_at: @now, removed_by: @by, removed_note: note)
      end
      point
    end

    private

    def checked(note, missing)
      note = note.to_s.strip
      raise Refused.new(missing, field: :note) if note.empty?
      raise Refused.new("Keep the reason under #{PenaltyPoint::NOTE_MAX} characters.", field: :note) if note.length > PenaltyPoint::NOTE_MAX

      note
    end
  end
end
