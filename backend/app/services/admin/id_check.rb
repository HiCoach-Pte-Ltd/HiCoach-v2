module Admin
  # Staff look at the pictures of a coach's ID (Coach::IdPictures), check the card with ICA or MOM, and press one of two
  # buttons. Each is recorded with who and when (CoachVerification), and deletes the pictures. seen: the ids of the pictures
  # the page showed, so that nobody decides about others.
  #
  # The number, the date of birth and the address on the card are written nowhere: there is no box for them, and a note with
  # an NRIC or FIN number in it is refused (Admin::Verification).
  class IdCheck
    ICA_PAGE = "https://ienquiry.ica.gov.sg/home.do".freeze
    ICA_ENQUIRY = "Enquiry on Validity of NRIC or Immigration Pass".freeze
    # Which card it was and who confirmed it, as staff pick it: what is left on record once the pictures are gone.
    CARDS = {
      "nric" => "NRIC, checked with ICA",
      "pass_ica" => "FIN card or work pass, checked with ICA",
      "pass_mom" => "Work pass, checked with MOM"
    }.freeze

    def initialize(coach_profile, by:, now: Time.current)
      @coach = coach_profile
      @now = now
      @verification = Verification.new(coach_profile, by: by, now: now)
    end

    # Returns what staff read. The pictures go with every ID that is ticked (Verification#give!).
    def fine!(card:, seen:)
      what = CARDS[card.to_s] or raise Refused.new("Pick which card it is and who you checked it with.", field: :card)
      @verification.give!("#{what}. The name and the face match.", id: true, certificate: false) { still_these!(seen) }
    end

    # reason: what the coach reads.
    def ask_again!(reason, seen:) = @verification.refuse_id!(reason) { still_these!(seen) }

    private

    # Inside the coach's lock.
    def still_these!(seen)
      waiting = IdPicture.waiting.where(coach_profile: @coach).pluck(:id)
      return if waiting.any? && waiting.sort == Array(seen).map(&:to_s).sort

      raise Refused, "These pictures are gone: someone else checked them, or the coach sent new ones. Look again below."
    end
  end
end
