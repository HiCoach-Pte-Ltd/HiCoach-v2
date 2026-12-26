module Disagreements
  # The photos and PDFs a side adds to its words about a lesson (spec, "Weather reports, coach no-show
  # and contests", Joshua, 11 Dec 2026). As with the coach's photo (Coach::Media), the browser or the
  # app asks for an upload link (start!) and sends the file straight to the bucket; then the files are
  # named when the words are sent (Write, through arrived! and attach) or added to them (add!). Both
  # sides and HiCoach's staff open them, through a link that soon stops working (link!).
  #
  # user: whoever adds them; side: "student" or "coach". The controller finds the lesson for that side.
  #
  # Refused (Requests::Refused): cant_add_files (HiCoach has decided, or this side can't send
  # anything), file_type, file_size, file_count, media_missing (a file that didn't arrive, or isn't
  # this person's) and media_unavailable (no bucket; MediaStore::Unavailable when it can't be reached).
  class Files
    UPLOAD_LINK = 15.minutes
    READ_LINK = 5.minutes
    # An upload that was never sent with any words is deleted after this long.
    UNSENT_KEPT = 1.day
    # Upload links one person may have waiting on one lesson in a day: room to try each file again, but no more
    # (each is a row and a bucket key until it is cleared). Recommended: Claude's choice, 21 Dec 2026.
    UNSENT_MAX = DisagreementFile::MAX_EACH_SIDE * 2

    # A link that shows the file.
    def self.link!(file)
      store = MediaStore.current || raise(Requests::Refused.new("media_unavailable", Copy.refusal("media_unavailable")))
      store.read_url(file.key, expires_in: READ_LINK)
    end

    # What each file is called, with its id, in order: "Photo 1", "Photo 2" and a PDF's own name. A
    # phone's name for a photo says nothing.
    def self.named(files)
      photos = 0
      files.map { |file| { id: file.id, label: file.pdf? ? file.name : "Photo #{photos += 1}" } }
    end

    # Deletes the files sent 2 years ago or more, and uploads that were never sent. One the bucket
    # can't delete now is tried again the next day. Returns how many were deleted, or nil with no bucket.
    def self.clear_old!(now:, store: MediaStore.current)
      return unless store

      old = DisagreementFile.where(attached_at: ..(now - DisagreementFile::KEPT))
      unsent = DisagreementFile.where(attached_at: nil, created_at: ..(now - UNSENT_KEPT))
      old.or(unsent).find_each.count do |file|
        store.delete(file.key)
        file.destroy!
      rescue MediaStore::Unavailable => e
        Rails.error.report(e, handled: true)
        false
      end
    end

    def initialize(lesson, user:, side:, now:, store: MediaStore.current)
      @lesson = lesson
      @user = user
      @side = side
      @now = now
      @store = store
    end

    # Where to send one file: { id, upload_url, headers, expires_at }.
    def start!(name:, content_type:, byte_size:)
      cant_add! unless Disagreements.writable?(@lesson, side: @side, now: @now) || Disagreements.files_addable?(@lesson, side: @side)
      refuse("file_count") if left.zero?
      refuse("file_count", "file_tries") if uploads.where(created_at: (@now - UNSENT_KEPT)..).count >= UNSENT_MAX
      extension = DisagreementFile::TYPES[content_type.to_s] || refuse("file_type")
      size = Integer(byte_size.to_s, 10, exception: false)
      refuse("file_size") unless size&.between?(1, DisagreementFile::MAX_BYTES)

      key = "disagreements/#{@lesson.id}/#{SecureRandom.uuid}.#{extension}"
      upload = store!.upload(key, content_type: content_type.to_s, max_bytes: DisagreementFile::MAX_BYTES, expires_in: UPLOAD_LINK)
      file = DisagreementFile.about(@lesson).create!(uploaded_by: @user, side: @side, key: key, name: clean(name), content_type: content_type.to_s)
      { id: file.id, upload_url: upload[:url], headers: upload[:headers], expires_at: (@now + UPLOAD_LINK).iso8601 }
    end

    # Adds files to the words this side has sent, and tells the other side. The Disagreement.
    def add!(ids)
      files = arrived!(ids)
      refuse("media_missing") if files.empty?

      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        Family.member!(@user, @lesson) if @side == "student"
        cant_add! unless Disagreements.files_addable?(@lesson, side: @side)
        @lesson.disagreement.with_lock do
          cant_add! if @lesson.disagreement.decided?
          attach(files, @lesson.disagreement)
        end
        Disagreements.tell_other_side(@lesson, side: @side, by: @user, kind: "lesson_disagreement_files_added")
      end
      @lesson.disagreement
    end

    # This person's uploads by those ids, once the bucket has them and they are what they were said to
    # be. It asks the bucket, so it runs before any lock is taken.
    def arrived!(ids)
      ids = Array(ids).map(&:to_s).compact_blank.uniq
      return [] if ids.empty?
      refuse("file_count") if ids.size > DisagreementFile::MAX_EACH_SIDE

      files = uploads.where(id: ids).order(:created_at).to_a
      refuse("media_missing") if files.size < ids.size
      files.each { check!(_1) }
    end

    # Inside the lock: the files count from now on.
    def attach(files, disagreement)
      refuse("file_count") if files.size > left
      files.each { _1.update!(disagreement: disagreement, attached_at: @now) }
      disagreement.files.reset
    end

    # This person's uploads for this lesson that aren't sent yet.
    def uploads = DisagreementFile.about(@lesson).where(side: @side, uploaded_by: @user, disagreement_id: nil)

    # How many more files this side can add.
    def left
      [ DisagreementFile::MAX_EACH_SIDE - DisagreementFile.about(@lesson).where(side: @side).where.not(disagreement_id: nil).count, 0 ].max
    end

    private

    # The bucket has the file, with the type and size it was sent as, and its first bytes are that
    # type's: a page sent as a "JPEG" is refused.
    def check!(file)
      info = store!.info(file.key) || refuse("media_missing")
      refuse("file_type") unless info[:content_type] == file.content_type && info[:byte_size].between?(1, DisagreementFile::MAX_BYTES)

      refuse("file_type") unless MediaStore.signed?(file.content_type, store!.start(file.key, MediaStore::SIGNATURE_BYTES))
    end

    # The file's own name, without any folder, or "File".
    def clean(name)
      name.to_s.scrub("").split(%r{[/\\]}).last.to_s.gsub(/[[:cntrl:]]/, "").strip.last(DisagreementFile::MAX_NAME).presence || "File"
    end

    def cant_add! = raise(Disagreements.refused("cant_add_files", @lesson))
    def store! = @store || refuse("media_unavailable")

    def refuse(code, words = code) = raise(Requests::Refused.new(code, Copy.refusal(words)))
  end
end
