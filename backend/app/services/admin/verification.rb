module Admin
  # The badge (spec, "Decisions of 21 Dec 2026"): staff tick what they checked, with a short note. An ID and a
  # coaching certificate make the coach verified; an ID alone reads "ID checked". It is taken away whole, with a
  # reason. Each step is recorded (CoachVerification); coach_profiles holds the badge now (id_checked_at,
  # verified_at; Coach::Badge says it to students).
  class Verification
    # An NRIC or FIN number, as somebody may type it.
    NRIC = /\b[STFGM][\s-]?\d{4}[\s-]?\d{3}[\s-]?[A-Z]\b/i

    def initialize(coach_profile, by:, now: Time.current)
      @coach = coach_profile
      @by = by
      @now = now
    end

    # id, certificate: what staff ticked. An ID checked before counts. A coach with the old app's mark keeps it with the ID
    # alone, which is enough for their first payout (Payouts::IdFirst). Returns what staff read.
    #
    # The block, if any, runs inside the coach's lock, and may refuse (Admin::IdCheck). The pictures of the ID go
    # (Coach::IdPictures::KEPT_AFTER_CHECK).
    def give!(note, id:, certificate:, &before)
      record!(note, "Write what you checked, for example \"Saw passport and STA certificate\".", before) do
        raise Refused, "#{name} is already verified." if @coach.both_checked?
        raise Refused.new("Tick \"ID\". A certificate alone gives no badge.", field: :id) unless id || @coach.id_checked?
        raise Refused.new("Tick \"Coaching certificate\" too. #{name}'s ID is already checked.", field: :certificate) if
          !certificate && @coach.id_checked?

        @coach.update!(id_checked_at: @coach.id_checked_at || @now, verified_at: @coach.verified_at || (@now if certificate))
        ::Coach::IdPictures.done_with(@coach, now: @now, kept: ::Coach::IdPictures::KEPT_AFTER_CHECK)
        certificate ? "given" : "id_checked"
      end
      ::Coach::IdPictures.delete_due(@coach, now: @now)
      certificate ? "#{name} is verified." : "#{name}'s ID is checked."
    end

    # New pictures of the ID are asked for, and the coach is told (D134, Joshua, 26 Dec 2026). note: what they read on the page.
    def refuse_id!(note, &before)
      record!(note, "Write what the coach should send instead. They read it.", before) do
        ::Coach::IdPictures.done_with(@coach, now: @now)
        "id_refused"
      end
      ::Coach::IdPictures.delete_due(@coach, now: @now)
      unless Identity::Access.refused?(@coach.user)
        waits = Payouts::IdFirst.waits?(@coach) && @coach.withdrawals.to_send.exists?
        Notify.record(user: @coach.user, kind: "id_picture_needed", data: { payout_waits: waits })
      end
      "#{name} is asked for new pictures. The old ones are deleted."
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
    def record!(note, missing, before = nil)
      note = note.to_s.strip
      raise Refused.new(missing, field: :note) if note.empty?
      raise Refused.new("Keep the note under #{CoachVerification::NOTE_MAX} characters.", field: :note) if note.length > CoachVerification::NOTE_MAX
      raise Refused.new("Leave the ID's number out. HiCoach doesn't keep it.", field: :note) if note.match?(NRIC)

      CoachLock.with(@coach) do
        @coach.reload
        before&.call
        @coach.verifications.create!(staff: @by, action: yield, note: note, created_at: @now)
      end
    end

    def name = @coach.user.name
  end
end
