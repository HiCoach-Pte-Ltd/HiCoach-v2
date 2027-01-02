require "test_helper"
require "support/v1_database"

# Given the made-up v1 reviews, favourites and coach tags (test/support/v1/about_coaches.rb), what v2 holds after the import.
class Import::V1::AboutCoachesTest < ActiveSupport::TestCase
  include V1Database::Connected

  # Monday 1 Mar 2027, noon in Singapore.
  NOW = Time.utc(2027, 3, 1, 4)

  def import(**options) = travel_to(NOW) { Import::V1::Run.call(write: true, **options) }

  # What the report says of the experience texts when v1's rows hold these values.
  def texts_with(values)
    rows = Import::V1::Source.method(:rows)
    changed = ->(sql) { sql.include?("FROM experiences ORDER") ? rows.call(sql).map { _1.merge(values) } : rows.call(sql) }
    Import::V1::Source.stub(:rows, changed) { import.tables["experiences"] }
  end

  def why(v1_table, name) = V1Import.find_by!(v1_table:, v1_id: V1Database.id(name)).skip_reason

  test "students see a moved coach's reviews with v1's stars, words and day, and nobody is told" do
    assert_no_difference -> { Notification.count } do
      import
    end

    shown = Reviews::Shown.list(moved(:daniel).coach_profile, now: NOW, limit: 5)
    assert_equal [ [ 5, "Patient with my kids." ], [ 4, "#{('Good drills. ' * 46).strip}…" ] ], shown.map { [ _1.stars, _1.words ] }
    assert_equal Time.utc(2026, 9, 1), Review.find_by!(author: moved(:lisa), coach_profile: moved(:daniel).coach_profile).updated_at
    assert_nil Review.find_by!(author: moved(:lisa), coach_profile: moved(:maya).coach_profile).words
  end

  test "a review by someone v1 had no name for doesn't show the start of their email" do
    import

    by_tom = -> { Reviews::Shown.list(moved(:daniel).coach_profile, now: NOW, limit: 5).last.author }
    assert_equal "A student", by_tom.call
    moved(:tom).update!(name: "Tom Lee", name_needed: false)
    assert_equal "Tom L.", by_tom.call
  end

  test "one author's two reviews of a coach become the last one, which they can change" do
    import

    ids = %w[review-lisa_first review-lisa_again].map { V1Import.find_by!(v1_table: "reviews", v1_id: V1Database.id(_1)).v2_id }
    assert_equal 1, ids.uniq.size
    assert Review.find(ids.first).update(stars: 4)
  end

  test "a review with no stars, of oneself, by a closed account or of a coach who is gone is left out" do
    import

    assert_equal %w[no_stars about_themselves person_not_moved coach_not_moved],
                 %w[review-no_stars review-own review-closed review-gone_coach].map { why("reviews", _1) }
  end

  test "a person keeps each favourite coach once" do
    report = import

    assert_equal [ moved(:daniel), moved(:maya) ].map(&:coach_profile).to_set, Favourite.where(user: moved(:lisa)).map(&:coach_profile).to_set
    assert_equal({ "same_person_and_coach" => 1 }, report.tables["favorites"].joined)
    assert_equal({ "coach_not_moved" => 1, "person_not_moved" => 1 }, report.tables["favorites"].skipped)
  end

  test "a coach keeps the tags v2 has, and the trial class tag is left out" do
    report = import

    daniel = moved(:daniel).coach_profile
    assert_equal %w[balls_provided kid_friendly], daniel.tags
    assert daniel.valid?, daniel.errors.full_messages.to_sentence
    assert_empty moved(:maya).coach_profile.tags
    assert_equal({ "coach_not_moved" => 1, "not_a_v2_tag" => 2 }, report.tables["categorizations"].skipped)
  end

  test "a table that isn't as the findings describe it is left out and counted, and the rest is imported" do
    columns = Import::V1::AboutCoaches::COLUMNS
    changed = columns.merge("reviews" => columns["reviews"].merge(person: %w[written_by]), "categories" => { tag: %w[label] })
    report = import(steps: [ Import::V1::People.new, Import::V1::Coaches.new, Import::V1::AboutCoaches.new(columns: changed) ])

    assert_equal({ "v1_columns_not_as_expected" => 8 }, report.tables["reviews"].skipped)
    assert_equal({ "v1_columns_not_as_expected" => 6 }, report.tables["categorizations"].skipped)
    assert_equal 0, Review.where(coach_profile: moved(:daniel).coach_profile).count
    assert_equal 2, report.tables["favorites"].written
  end

  test "a coach's experience texts follow their bio, whole, under a heading for each kind" do
    report = import

    long = ("Coached at a club. " * 300).strip
    assert_equal "Tennis coach in Bishan.\n\nPlaying experience:\nNational juniors, 2009.\nSchool squad captain, 2012.\n\nCoaching experience:\n#{long}",
                 moved(:daniel).coach_profile.bio
    assert_equal "Coaching experience:\nTen years with beginners.\n\nExperience:\nUmpire at club level.", moved(:maya).coach_profile.bio

    texts = report.tables["experiences"]
    assert_equal [ 8, 6 ], [ texts.in_v1, texts.written ]
    assert_equal({ "coach_not_moved" => 1, "no_text" => 1 }, texts.skipped)
    assert_equal({ "kind_not_playing_or_coaching" => 1 }, texts.notes, "one coach's word alone is only counted")
  end

  test "the report names v1's words for a kind or an owner it didn't expect, and never what a person typed" do
    notes = texts_with("kind" => nil, "owner" => "User").notes
    assert_equal({ "kind_empty" => 6, "kind_not_playing_or_coaching" => 6, "owner_User" => 8, "owner_not_a_coach" => 8 }, notes)
  end

  test "a longer name for the two kinds is known too" do
    assert_empty texts_with("kind" => "Coaching Experience").notes
  end

  test "a sentence in place of the kind is only counted" do
    assert_equal({ "kind_not_playing_or_coaching" => 6 }, texts_with("kind" => "Call me at home, after 6 pm.").notes)
  end

  test "a coach who already has a profile in v2 keeps the bio they wrote there, and v1's texts are left out" do
    kept = CoachProfile.create!(user: users(:priya), bio: "Written in v2.")
    import

    assert_equal "Written in v2.", kept.reload.bio
    assert_equal "coach_not_moved", why("experiences", "experience-priya")
  end

  test "when the experience texts' columns have other names the whole import stops, says which, and writes nothing" do
    columns = Import::V1::AboutCoaches::COLUMNS
    wrong = columns.merge("experiences" => columns["experiences"].merge(words: %w[essay story]))
    coaches = CoachProfile.count

    [ true, false ].each do |write|
      error = assert_raises(Import::V1::AboutCoaches::ColumnsNotAsExpected) do
        travel_to(NOW) { Import::V1::Run.call(write:, steps: [ Import::V1::People.new, Import::V1::Coaches.new, Import::V1::AboutCoaches.new(columns: wrong) ]) }
      end
      assert_equal "The v1 import stopped and nothing was written. v1's table experiences isn't as expected: not found: words (essay or story). " \
                   "It has: created_at, description, experienceable_id, experienceable_type, id, resource, updated_at. " \
                   "Send Claude this message; the names go in Import::V1::AboutCoaches::COLUMNS.", error.message
    end
    assert_equal [ coaches, 0 ], [ CoachProfile.count, V1Import.count ]
  end

  test "a moved text over v2's limit shows whole on the coach's page and doesn't stop the coach changing another setting" do
    import

    daniel = moved(:daniel).coach_profile
    assert_operator daniel.bio.length, :>, CoachProfile::BIO_LENGTH
    Coach::Settings.new(daniel).update!({ "custom_times" => false, "about" => daniel.bio })
    assert_not daniel.reload.custom_times
    assert_equal daniel.bio, Student::BookingPage.new(daniel, nil, now: NOW).about
  end

  test "importing a second time adds no text twice" do
    import
    before = moved(:daniel).coach_profile.bio

    assert_raises(Import::V1::Run::AlreadyImported) { import }
    assert_equal before, moved(:daniel).coach_profile.reload.bio
  end

  test "a package's bullet points are recorded as left out, as v2's packages have no text" do
    report = import

    assert_equal({ "v2_packages_have_no_text" => 2 }, report.tables["achievements"].skipped)
    assert_equal "v2_packages_have_no_text", why("achievements", "bullet-daniel_ten")
  end
end
