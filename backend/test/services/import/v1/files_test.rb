require "test_helper"
require "support/v1_database"
require "vips"

# Coaches' photos and intro videos from a made-up copy of v1's files (test/support/v1/files.rb), after the import.
class Import::V1::FilesTest < ActiveSupport::TestCase
  include V1Database::Connected

  Files = Import::V1::Files

  def setup
    Import::V1::Run.call(write: true)
    @store = MediaStore::Fake.new
  end

  def profile(name) = moved(name).coach_profile

  def move(write: true, store: @store, **folder)
    V1Files.folder(**folder) { |dir| Files.call(folder: dir, write:, store:) }
  end

  # The whole photo in v2's store, opened.
  def photo(name)
    key = profile(name).photo_key
    Vips::Image.new_from_buffer(@store.start(key, @store.info(key)[:byte_size]), "")
  end

  test "each moved coach gets their newest real photo and their intro video, and every other file is counted" do
    report = move

    photos, videos = report.tables.values_at("profile photos", "coaches' videos")
    assert_equal [ 8, 3 ], [ photos.in_v1, photos.written ]
    assert_equal({ "an_older_one" => 1, "coach_not_moved" => 1, "not_a_coach" => 1, "placeholder_picture" => 1, "type_not_taken" => 1 }, photos.skipped)
    assert_equal [ 5, 4, { "not_the_intro_video" => 1 } ], [ videos.in_v1, videos.written, videos.skipped ]

    daniel = profile(:daniel)
    assert_match %r{\Acoaches/#{daniel.id}/photo/[\h-]{36}\.jpg\z}, daniel.photo_key
    assert_match(/\.mp4\z/, daniel.video_key)
    assert_equal V1Files::ALL[:daniel_intro], @store.start(daniel.video_key, 10_000)
    assert_match(/\.mov\z/, profile(:maya).video_key)
    assert_equal "video/quicktime", @store.info(profile(:maya).video_key)[:content_type]
    assert_nil profile(:ben).photo_key
    # The coach app shows them as its own.
    shown = Coach::Media.new(daniel, store: @store).call
    assert_equal "video/mp4", shown[:video][:content_type]
    assert shown[:photo][:url]
  end

  test "a photo becomes an upright square of 1080 px at most, from the middle, a JPEG with nothing about where it was taken" do
    # Sideways, as a phone saves it: orientation 6 is turned a quarter to the right when shown.
    sideways = Vips::Image.new_from_buffer(V1Files.picture(1600, 1200), "").mutate { |image| image.set_type!(GObject::GINT_TYPE, "orientation", 6) }
                          .write_to_buffer(".jpg")
    assert_equal 6, Vips::Image.new_from_buffer(sideways, "").get("orientation")
    with_file(:maya, sideways) { move(with: { maya: sideways }) }

    daniel = photo(:daniel)
    assert_equal [ 1080, 1080, "jpegload_buffer" ], [ daniel.width, daniel.height, daniel.get("vips-loader") ]
    # Red on the left and blue on the right still, so the middle was kept.
    assert_operator daniel.getpoint(100, 500).first, :>, 180
    assert_operator daniel.getpoint(980, 500).last, :>, 180

    maya = photo(:maya)
    assert_equal [ 1080, 1080 ], [ maya.width, maya.height ]
    assert_operator maya.getpoint(500, 100).first, :>, 180, "the left half is on top once it is upright"
    assert_operator maya.getpoint(500, 980).last, :>, 180
    assert_empty maya.get_fields.grep(/exif|orientation/)

    assert_equal [ 500, 500 ], [ photo(:in_v2_already).width, photo(:in_v2_already).height ], "a small photo isn't blown up"
  end

  test "a missing or broken file is counted and the rest still move" do
    report = move(without: %i[daniel_new maya_intro], with: { maya: V1Files::ALL[:maya].byteslice(0, 200), daniel_intro: "x" * V1Files::ALL[:daniel_intro].bytesize })

    assert_equal [ 1, 1 ], report.tables["profile photos"].skipped.values_at("not_in_the_folder", "broken_file")
    assert_equal [ 1, 1 ], report.tables["coaches' videos"].skipped.values_at("not_in_the_folder", "broken_file")
    assert_nil profile(:daniel).photo_key, "an older photo doesn't take the place of one that is missing"
    assert profile(:in_v2_already).photo_key
  end

  test "a photo v1 itself holds only half of is broken" do
    half = V1Files::ALL[:daniel_new].byteslice(0, V1Files::ALL[:daniel_new].bytesize / 2)
    with_file(:daniel_new, half) { assert_equal 1, move(with: { daniel_new: half }).tables["profile photos"].skipped["broken_file"] }
  end

  test "a file over the app's limit is too big" do
    Coach::Media::KINDS.fetch("photo").stub(:[], ->(key) { key == :max_bytes ? 100 : Coach::Media::KINDS.fetch("photo").fetch(key) }) do
      assert_equal 4, move.tables["profile photos"].skipped["too_big"]
    end
  end

  test "a dry run checks every file, counts the same and keeps nothing" do
    dry = move(write: false)

    assert_match(/dry run. Nothing was written/, dry.to_s)
    assert_equal [ nil, nil, false ], [ profile(:daniel).photo_key, profile(:daniel).video_key, V1Import.exists?(v1_table: "active_storage_blobs") ]
    assert_equal dry.tables, move.tables
    assert_equal dry.tables, dry.tables.slice("profile photos", "coaches' videos")
  end

  test "it can be run again: what moved stays, what was missing is tried again, and what a coach took down stays down" do
    move(without: %i[maya])
    kept = profile(:daniel).photo_key
    profile(:daniel).update!(video_key: nil)

    again = move
    assert_equal [ 1, 2 ], again.tables["profile photos"].then { [ _1.written, _1.joined["moved_before"] ] }
    assert_equal [ 0, 4 ], again.tables["coaches' videos"].then { [ _1.written, _1.joined["moved_before"] ] }
    assert_equal [ kept, nil ], [ profile(:daniel).photo_key, profile(:daniel).video_key ]
    assert profile(:maya).photo_key
  end

  test "a photo the coach added in v2 stands, and a closed login gets nothing" do
    profile(:daniel).update!(photo_key: "coaches/own.jpg")
    moved(:maya).update_columns(closed_at: Time.current)

    report = move
    assert_equal [ 1, 1 ], report.tables["profile photos"].skipped.values_at("has_one_in_v2", "login_closed_in_v2")
    assert_equal "coaches/own.jpg", profile(:daniel).photo_key
    assert_nil profile(:maya).photo_key
  end

  test "a photo the coach adds while it runs stands, and the moved file isn't left behind" do
    daniel = profile(:daniel)
    store = @store
    store.define_singleton_method(:write) do |key, data, content_type:|
      super(key, data, content_type:)
      daniel.update!(photo_key: "coaches/own.jpg") if key.include?("#{daniel.id}/photo")
    end

    assert_equal 1, move.tables["profile photos"].skipped["has_one_in_v2"]
    assert_equal "coaches/own.jpg", daniel.reload.photo_key
    assert_equal [ true ], store.deleted.map { _1.start_with?("coaches/#{daniel.id}/photo/") }
  end

  test "the names to copy are only the files it would open" do
    wanted = %i[daniel_new daniel_intro maya maya_intro priya priya_intro ben ben_intro].map { V1Files.key(_1) }
    assert_equal wanted.sort, Files.wanted.sort
    move
    assert_equal [ V1Files.key(:ben) ], Files.wanted
  end

  test "it writes nothing without a storage, without an import, or in a rehearsal's database" do
    assert_raises(Files::NoPlace) { move(store: nil) }
    assert move(store: nil, write: false)

    refused = Import::V1::ContactScrub::Refused
    Import::V1::ContactScrub.stub(:check_plain_import!, -> { raise refused, "a rehearsal" }) { assert_raises(refused) { move } }

    ENV["HICOACH_REHEARSAL_DATABASE"] = "a_name_without_the_word"
    assert_raises(Files::NoPlace) { move }
    ENV.delete("HICOACH_REHEARSAL_DATABASE")

    V1Import.delete_all
    assert_raises(Files::NothingImported) { move }
  ensure
    ENV.delete("HICOACH_REHEARSAL_DATABASE")
  end

  # v1's record of a file says `bytes` is what it holds, during the block. v1's copy can't be written to, so its answer is changed.
  def with_file(name, bytes)
    rows = Import::V1::Source.method(:rows)
    changed = lambda do |sql|
      rows.call(sql).map { |row| row["key"] == V1Files.key(name) ? row.merge("byte_size" => bytes.bytesize, "checksum" => Digest::MD5.base64digest(bytes)) : row }
    end
    Import::V1::Source.stub(:rows, changed) { yield }
  end
end
