module Admin
  # Staff look at the pictures of a coach's ID (Coach::IdPictures), check the card on ICA's own page, and press one of two
  # buttons. Each is recorded with who and when (CoachVerification), and deletes the pictures. seen: the ids of the pictures
  # the page showed, so that nobody decides about others.
  #
  # The number, the date of birth and the address on the card are written nowhere: there is no box for them, and a note with
  # an NRIC or FIN number in it is refused (Admin::Verification).
  class IdCheck
    ICA_PAGE = "https://ienquiry.ica.gov.sg/home.do".freeze
    ICA_ENQUIRY = "Enquiry on Validity of NRIC or Immigration Pass".freeze
    NOTE = "Checked the pictures of the ID, and the card with ICA.".freeze

    def initialize(coach_profile, by:, now: Time.current)
      @coach = coach_profile
      @now = now
      @verification = Verification.new(coach_profile, by: by, now: now)
    end

    # Returns what staff read. The pictures go with every ID that is ticked (Verification#give!).
    def fine!(seen:) = @verification.give!(NOTE, id: true, certificate: false) { still_these!(seen) }

    # reason: what the coach reads.
    def ask_again!(reason, seen:) = @verification.refuse_id!(reason) { still_these!(seen) }

    private

    # Inside the coach's lock.
    def still_these!(seen)
      return if IdPicture.waiting.where(coach_profile: @coach).pluck(:id).sort == Array(seen).map(&:to_s).sort

      raise Refused, "These pictures are gone: someone else checked them, or the coach sent new ones. Look again below."
    end
  end
end
