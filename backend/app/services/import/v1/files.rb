module Import
  module V1
    # Coaches' real profile photos and intro videos, from a copy of v1's file storage
    # (docs/superpowers/plans/2026-12-12-v1-import.md, piece 10; docs/migration/v1-findings.md, "Files" and 9.20).
    # v1 keeps every file under a random name (active_storage_blobs.key). The person running this copies the files it
    # names into a folder, and this reads that folder and puts each one in v2's own storage (MediaStore). v1's storage
    # is never reached from here.
    #
    # It runs after the import. A dry run unless told to write: it opens, checks and resizes every file and keeps none.
    # It can be run again: a file already moved is left as it is, also when the coach has taken it down since, and a
    # file that was missing is tried again. It doesn't run under Quiet, because v2's storage is reached over the web. It
    # touches nothing but that storage, the two columns and v1_imports, and tells nobody.
    #
    # A file is checked as the coach app's own uploads are (Coach::Media): its real type, and its size. A photo then
    # becomes what the app sends: upright, cut to a square from the middle, 1080 px at most, a JPEG with no place or
    # camera details in it. A video's length isn't measured.
    #
    # Left out, with the reason code it counts:
    #   placeholder_picture     the picture v1 made for a new user
    #   not_a_coach             a student's or a parent's photo: v2 has no place for one
    #   coach_not_moved, login_closed_in_v2
    #   not_the_intro_video     the coach's other video (9.20)
    #   an_older_one            the coach has a newer photo or video in v1
    #   has_one_in_v2           the coach added one in v2: theirs stands
    #   not_in_the_folder       the file isn't there
    #   broken_file             its size or its checksum isn't what v1 has, or the photo can't be opened
    #   type_not_taken, too_big what the app refuses too
    class Files
      class NothingImported < StandardError; end
      class NoPlace < StandardError; end

      ATTACHED = <<~SQL.freeze
        SELECT a.record_type, a.record_id::text AS record_id, a.name, b.id::text AS id, b.key, b.content_type, b.byte_size, b.checksum,
               coalesce(b.metadata LIKE '%robohash%', false) AS placeholder
        FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = a.blob_id
        WHERE (a.record_type = 'User' AND a.name = 'avatar') OR (a.record_type = 'Coach' AND a.name IN ('intro', 'student_showcase'))
        ORDER BY a.created_at DESC, b.id
      SQL
      # Active Storage's names are letters and digits. Anything else could point outside the folder.
      NAME = /\A[a-zA-Z0-9_-]+\z/
      SIDE = 1080
      QUALITY = 88

      # folder: the copied files, each under its v1 name.
      def self.call(folder:, write: false, store: MediaStore.current)
        if write
          ContactScrub.check_plain_import!
          raise NoPlace, "This is a rehearsal (#{ContactScrub::SITE}), so only a dry run works here." if ENV[ContactScrub::SITE].present?
          raise NoPlace, "v2 has no storage for files here (MEDIA_BUCKET), so there is nowhere to put them." unless store
        end
        new(folder:, write:, store:).call
      end

      # The v1 names of the files a run would open, to copy only those. The names are random and say nothing of anyone.
      def self.wanted = new(folder: nil, write: false, store: nil).wanted

      def initialize(folder:, write:, store:)
        raise NothingImported, "v2 holds no import from v1, so there are no coaches to give a photo to. Run v1:import first." unless V1Import.exists?

        @folder = folder
        @write = write
        @store = store
      end

      def wanted = Run.without_sql_log { read_v1.filter_map { |row| row["key"] unless settled(row) } }

      def call
        Run.without_sql_log do
          outcomes = read_v1.map { |row| [ row["record_type"] == "User" ? "profile photos" : "coaches' videos", settled(row) || move(row) ] }
          Report.new(wrote: @write).tap do |report|
            outcomes.group_by(&:first).sort.each do |kind, rows|
              counts = rows.map(&:last).tally
              report.add(kind, in_v1: rows.size, written: counts.delete(:written).to_i, joined: counts.slice("moved_before"), skipped: counts.except("moved_before"))
            end
          end
        end
      end

      private

      def read_v1
        moved = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        @profiles = CoachProfile.where(id: moved.values).includes(:user).index_by(&:id)
        @by_coach = moved.transform_values { @profiles[_1] }
        coaches = Source.rows("SELECT id, user_id FROM coaches")
        @coach_users = coaches.map { _1["user_id"] }.to_set
        @by_user = coaches.filter_map { |coach| [ coach["user_id"], @by_coach[coach["id"]] ] if @by_coach[coach["id"]] }.to_h
        @before = V1Import.where(v1_table: "active_storage_blobs").pluck(:v1_id).to_set
        @chosen = Set.new
        Source.rows(ATTACHED)
      end

      # What becomes of a file without opening it, or nil when it has to be opened. Newest first, so the first of a
      # coach's photos is the one that is used.
      def settled(row)
        return "placeholder_picture" if row["placeholder"]
        return "not_the_intro_video" if row["name"] == "student_showcase"
        return "not_a_coach" if row["record_type"] == "User" && !@coach_users.include?(row["record_id"])

        coach = coach_of(row) or return "coach_not_moved"
        return "an_older_one" unless @chosen.add?([ coach.id, kind(row) ])
        return "moved_before" if @before.include?(v1_id(row))
        return "login_closed_in_v2" if Identity::Access.closed?(coach.user)

        "has_one_in_v2" if coach["#{kind(row)}_key"]
      end

      # The kind of file, as Coach::Media names it.
      def kind(row) = row["record_type"] == "User" ? "photo" : "video"
      def coach_of(row) = (row["record_type"] == "User" ? @by_user : @by_coach)[row["record_id"]]
      # v1_imports keeps uuids; an id of another kind gets one made from it, the same every time.
      def v1_id(row) = row["id"].match?(/\A\h{8}(-\h{4}){3}-\h{12}\z/) ? row["id"] : Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, "blob-#{row['id']}")

      def move(row)
        spec = ::Coach::Media::KINDS.fetch(kind(row))
        path = File.join(@folder, row["key"]) if row["key"].to_s.match?(NAME)
        return "not_in_the_folder" unless path && File.file?(path)
        return "broken_file" unless File.size(path) == row["byte_size"].to_i && Digest::MD5.file(path).base64digest == row["checksum"]
        return "too_big" if File.size(path) > spec[:max_bytes]

        type = type_of(path, spec[:types].keys) or return "type_not_taken"
        data = kind(row) == "photo" ? square(path) : File.binread(path)
        return "broken_file" unless data

        type = "image/jpeg" if kind(row) == "photo"
        @write ? keep(row, data, type, spec[:types][type]) : :written
      end

      # What the file is, from how it begins. An MP4 and a MOV begin alike: Apple's says "qt", or opens with another box.
      def type_of(path, types)
        start = File.binread(path, MediaStore::SIGNATURE_BYTES)
        found = types.select { MediaStore.signed?(_1, start) }
        return found.first unless found.include?("video/quicktime")

        found.include?("video/mp4") && start.byteslice(8, 2) != "qt" ? "video/mp4" : "video/quicktime"
      end

      # The photo as the coach app would have sent it, or nil when it can't be opened.
      def square(path)
        require "vips" # here and not at the top: only this command needs it, and the server loads every class at its start

        photo = Vips::Image.new_from_file(path, fail_on: :truncated).autorot
        side = [ photo.width, photo.height ].min
        photo = photo.crop((photo.width - side) / 2, (photo.height - side) / 2, side, side)
        photo = photo.resize(SIDE.fdiv(side)) if side > SIDE
        photo = photo.colourspace(:srgb)
        photo = photo.flatten(background: 255) if photo.has_alpha?
        photo.jpegsave_buffer(Q: QUALITY, keep: :none)
      rescue Vips::Error
        nil
      end

      # Under a name made from v1's, so a run that stopped halfway writes over its own file and leaves no second one.
      def keep(row, data, type, extension)
        coach = coach_of(row)
        key = "coaches/#{coach.id}/#{kind(row)}/#{Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, row['key'])}.#{extension}"
        @store.write(key, data, content_type: type)
        shown = ApplicationRecord.transaction do
          free = CoachProfile.where(id: coach.id)
          now = Time.current
          changed = if kind(row) == "photo" then free.where(photo_key: nil).update_all(photo_key: key, updated_at: now)
          else free.where(video_key: nil).update_all(video_key: key, updated_at: now)
          end
          V1Import.insert_all!([ { v1_table: "active_storage_blobs", v1_id: v1_id(row), v2_table: "coach_profiles", v2_id: coach.id, created_at: now } ]) if changed == 1
          changed
        end
        return :written if shown == 1

        @store.delete(key)
        "has_one_in_v2"
      end
    end
  end
end
