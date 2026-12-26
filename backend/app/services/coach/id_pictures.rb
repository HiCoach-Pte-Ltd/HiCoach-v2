module Coach
  # A coach sends a picture of each side of their ID, and HiCoach's staff check it by hand (Admin::IdCheck; D132, Joshua,
  # 26 Dec 2026), for the first payout (Payouts::IdFirst) and for the "Verified Coach" mark. As with the photos of a
  # disagreement, the app asks for an upload link (start!), sends the file straight to the private bucket (MediaStore.for_ids),
  # and names both files when it sends them (send!).
  #
  # Only staff can open them, through HiCoach's own server (Admin::IdChecksController): no link to a file is ever given out.
  # They are deleted once staff have pressed a button (discard; D133, Joshua, 26 Dec 2026), and when the account closes or the coach
  # is removed, unless a first payout waits for them (leave).
  #
  # Refused (Requests::Refused): id_checked, id_waiting (sent already), id_sides, id_tries, file_type, file_size, media_missing
  # and media_unavailable.
  class IdPictures
    UPLOAD_LINK = 15.minutes
    # How long pictures are kept after staff said that the ID is fine: not at all (D133, Joshua, 26 Dec 2026, unless
    # Airwallex or a lawyer says that HiCoach must keep them). When this changes, so do the words that say they are deleted: DELETED,
    # Coach::CloseAccount, the staff's page and handbook, docs/requirements.md.
    KEPT_AFTER_CHECK = 0.seconds
    # An upload that was never sent is deleted after this long.
    UNSENT_KEPT = 1.day
    # Upload links a coach can ask for in a day: both sides, ten times.
    TRIES = 20

    LABELS = { "front" => "Front", "back" => "Back" }.freeze
    # Joshua, 26 Dec 2026: coaches are told the reason. Never that a law asks for it: nobody has confirmed that.
    WHY = "We check who you are before your first payout. This helps prevent fraud and money laundering.".freeze
    WHAT = "Send a picture of the front and of the back of your NRIC, FIN card or work pass. The date of issue is on the back.".freeze
    WHO = "Only HiCoach's staff see the pictures. They compare them with your name and profile photo, and check the card with ICA or MOM.".freeze
    DELETED = "HiCoach deletes the pictures after the check.".freeze
    TEST_SITE = "This is the test site. Don't send your real ID: any picture will do.".freeze
    SENT = "HiCoach has your pictures and is checking them. You don't need to do anything.".freeze
    CHECKED = "HiCoach has checked your ID.".freeze

    # The coaches whose pictures wait for staff, the longest wait first: { coach_profile_id => sent_at }.
    def self.waiting = IdPicture.waiting.group(:coach_profile_id).minimum(:sent_at).sort_by(&:last).to_h
    def self.waiting?(coach) = IdPicture.waiting.exists?(coach_profile_id: coach.id)
    def self.waiting_count = IdPicture.waiting.distinct.count(:coach_profile_id)

    # Staff no longer have to look at this coach's pictures: they stop showing at once, and are to be deleted, those that were
    # sent after `kept`. In the same transaction as what staff decided, so that a server that stops in between leaves none.
    def self.done_with(coach, now:, kept: 0.seconds)
      pictures = IdPicture.where(coach_profile_id: coach.id)
      pictures.waiting.update_all(delete_at: now + kept)
      pictures.where(delete_at: nil).update_all(delete_at: now)
    end

    # Deletes the files that are to be deleted by now. Never inside a lock: it asks the bucket. The daily job does what this
    # can't, or never came to.
    def self.delete_due(coach, now:)
      IdPicture.where(coach_profile_id: coach.id, delete_at: ..now).to_a.each { delete(_1, now: now) }
    end

    def self.discard(coach, now:)
      done_with(coach, now: now)
      delete_due(coach, now: now)
    end

    # The coach closed their account or was removed. They can't send pictures again, so those that a first payout waits for
    # stay until staff have checked them.
    def self.leave(coach, now:)
      discard(coach, now: now) unless Payouts::IdFirst.waits?(coach) && money_left?(coach, now)
    end

    # The files of every picture, sent or not, before the rows are emptied (Import::V1::Emptying): nobody could find them
    # after it. Raises MediaStore::Unavailable, also with no bucket.
    def self.delete_files!
      return if IdPicture.none?

      store = MediaStore.for_ids or raise MediaStore::Unavailable, "no bucket for IDs to delete from"
      IdPicture.pluck(:key).each { store.delete(_1) }
    end

    # Every day: what discard couldn't delete, uploads that were never sent, and the pictures of a coach who left and for whom
    # no payout waits any more. Returns how many are gone, or nil with no bucket.
    def self.clear!(now:)
      return unless MediaStore.for_ids

      before = IdPicture.count
      CoachProfile.where(id: IdPicture.waiting.select(:coach_profile_id)).includes(:user).each do |coach|
        leave(coach, now: now) if coach.removed_at || Identity::Access.closed?(coach.user)
      end
      IdPicture.where(delete_at: ..now).or(IdPicture.where(sent_at: nil, created_at: ..now - UNSENT_KEPT)).find_each { delete(_1, now: now) }
      before - IdPicture.count
    end

    def self.money_left?(coach, now)
      coach.withdrawals.to_send.exists? || Wallet.available_cents(coach, now).positive? || Wallet.pending_earnings(coach, now).exists?
    end
    private_class_method :money_left?

    # The row stays while the upload link works: with the file gone, the link could be used once more.
    def self.delete(picture, now:)
      store = MediaStore.for_ids or raise MediaStore::Unavailable, "no bucket for IDs to delete from"
      store.delete(picture.key)
      picture.destroy! if picture.created_at <= now - UPLOAD_LINK
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
    end
    private_class_method :delete

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now
    end

    # "send", "waiting" (staff look at them) or "checked".
    def state
      return "checked" if @coach.id_checked?

      waiting.exists? ? "waiting" : "send"
    end

    # Why staff asked for new pictures, in their words; nil otherwise.
    def asked_again
      return unless state == "send"

      last = @coach.verifications.max_by(&:created_at)
      last.note if last&.action == "id_refused"
    end

    # The screen.
    def call
      now_at = state
      { title: "Your ID", state: now_at, lines: lines(now_at), asked_again_line: (again = asked_again) && "HiCoach needs new pictures: #{again}",
        sides: (IdPicture::SIDES.map { { side: _1, label: LABELS.fetch(_1) } } if now_at == "send") || [],
        max_bytes: IdPicture::MAX_BYTES, button: ("Send to HiCoach" if now_at == "send") }
    end

    # The row in Settings, and in Wallet while a first payout waits. Nil once the ID is checked, and when nothing needs it: a
    # coach with the old app's mark whose first payout went out.
    def row
      case state
      when "waiting" then { title: "Your ID is being checked", line: SENT, button: "Open" }
      when "send"
        return if @coach.verified? && !first_payout?

        { title: "Send a picture of your ID", button: "Send",
          line: asked_again ? "HiCoach needs new pictures." : "HiCoach checks it #{waits_for}." }
      end
    end

    # Where to send one picture: { id, upload_url, headers, expires_at }.
    def start!(side:, content_type:, byte_size:)
      refuse_unless_open!
      refuse("id_sides") unless IdPicture::SIDES.include?(side.to_s)
      refuse("id_tries") if IdPicture.where(coach_profile: @coach, created_at: (@now - 1.day)..).count >= TRIES
      extension = IdPicture::TYPES[content_type.to_s] || refuse("file_type", "Pick a JPG or PNG photo.")
      refuse("file_size") unless Integer(byte_size.to_s, 10, exception: false)&.between?(1, IdPicture::MAX_BYTES)

      key = "ids/#{@coach.id}/#{SecureRandom.uuid}.#{extension}"
      upload = store.upload(key, content_type: content_type.to_s, max_bytes: IdPicture::MAX_BYTES, expires_in: UPLOAD_LINK)
      picture = IdPicture.create!(coach_profile: @coach, side: side.to_s, key: key, content_type: content_type.to_s, created_at: @now)
      { id: picture.id, upload_url: upload[:url], headers: upload[:headers], expires_at: (@now + UPLOAD_LINK).iso8601 }
    end

    # Sends one picture of each side to staff. Returns the screen.
    def send!(ids)
      ids = Array(ids).map(&:to_s).uniq
      # Sent again, as the answer was lost.
      return call if ids.any? && waiting.pluck(:id).sort == ids.sort

      refuse_unless_open!
      pictures = IdPicture.where(coach_profile: @coach, sent_at: nil, delete_at: nil, id: ids).to_a
      refuse("media_missing") if pictures.size < ids.size
      refuse("id_sides") unless pictures.map(&:side).sort == IdPicture::SIDES.sort
      # It asks the bucket, so before the lock.
      pictures.each { check!(_1) }
      CoachLock.with(@coach) do
        @coach.reload
        refuse_unless_open!
        refuse("media_missing") unless IdPicture.where(id: ids, delete_at: nil).update_all(sent_at: @now) == ids.size
      end
      call
    end

    private

    def waiting = IdPicture.waiting.where(coach_profile: @coach)

    def lines(now_at)
      case now_at
      when "checked" then [ CHECKED ]
      when "waiting" then [ SENT ]
      else [ first_payout? ? WHY : "HiCoach checks your ID #{waits_for}.", WHAT, WHO, DELETED, (TEST_SITE if ENV["HICOACH_STAGING"] == "1") ].compact
      end
    end

    def first_payout? = Payouts::IdFirst.waits?(@coach)
    def waits_for = first_payout? ? "before your first payout" : "for the Verified Coach mark"

    def refuse_unless_open!
      case state
      when "checked" then refuse("id_checked")
      when "waiting" then refuse("id_waiting")
      end
    end

    # The bucket has the file, with the type and size it was sent as, and its first bytes are that type's.
    def check!(picture)
      info = store.info(picture.key) || refuse("media_missing")
      right = info[:content_type] == picture.content_type && info[:byte_size].between?(1, IdPicture::MAX_BYTES) &&
              MediaStore.signed?(picture.content_type, store.start(picture.key, MediaStore::SIGNATURE_BYTES))
      refuse("file_type", "Pick a JPG or PNG photo.") unless right
    end

    def store
      MediaStore.for_ids || begin
        Rails.error.report(MediaStore::Unavailable.new("ID_BUCKET isn't set, so no coach can send a picture of their ID"), handled: true)
        refuse("media_unavailable")
      end
    end

    def refuse(code, words = Copy.refusal(code)) = raise(::Requests::Refused.new(code, words))
  end
end
