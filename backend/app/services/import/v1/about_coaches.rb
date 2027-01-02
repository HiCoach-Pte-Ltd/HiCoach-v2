module Import
  module V1
    # What people said and kept about a coach in v1, and what coaches said of themselves: reviews, favourites,
    # coach tags and experience texts (docs/superpowers/plans/2026-12-12-v1-import.md, piece 14; docs/migration/v1-findings.md,
    # 9.1, decided by Joshua on 12 Dec 2026). Runs after People and Coaches. Nobody is told: the rows are
    # inserted as they are, so no coach gets a notice of a new review.
    #
    # Reviews: the stars and the words, with the author's name shown as any review's, dated as in v1. v2 has one
    # for each author and coach: the one last changed is kept and the others are joined to it. Words over v2's
    # 600 characters are cut at a space (note words_cut). Photos are not carried: v2's reviews have none yet.
    # Favourites: one for each person and coach.
    # Tags: v1's tag of the same name as one of v2's (CoachProfile::TAGS).
    #
    # Experience texts: added after the coach's bio, whole, under "Playing experience:" and "Coaching experience:"
    # (a kind v1 calls something else goes under "Experience:"). The coach's page shows it as "About Daniel".
    # Their column names are v1's own (the dry run of 2 Jan 2027). Were they to change, the whole import stops
    # (ColumnsNotAsExpected). What resource and experienceable_type hold is not known yet: the report counts another kind
    # and an owner that isn't a coach, and names what v1 calls them (words_of).
    # Packages' bullet points: v2's packages hold no text, so each is recorded as left out.
    #
    # Left out, with the reason code the report counts:
    #   coach_not_moved, person_not_moved   piece 3 or 1 left one side out, or it is no longer in v1
    #   about_themselves                    a coach's review of themselves, or themselves as a favourite
    #   no_stars                            the rating isn't 1 to 5
    #   not_a_v2_tag                        "Trial Class", which Joshua dropped on 21 Dec 2026, or a tag v2 doesn't know
    #   no_text                             an experience with nothing written in it
    #   v2_packages_have_no_text            a package's bullet point
    #   v1_columns_not_as_expected          the table isn't as the findings describe it: none of its rows is read
    #
    # The findings describe these tables in words, not column for column, so each column is looked for by the
    # names it may have (COLUMNS). One that isn't there leaves the table out and says so in the report; it
    # doesn't stop the import.
    class AboutCoaches
      # Says what v1's table has in place of what was looked for: names of columns only, never a row.
      class ColumnsNotAsExpected < StandardError
        def initialize(table, looked_for, has)
          missing = looked_for.reject { |_, names| names.intersect?(has) }.map { |what, names| "#{what} (#{names.join(' or ')})" }
          super("The v1 import stopped and nothing was written. v1's table #{table} isn't as expected: not found: " \
                "#{missing.join(', ').presence || 'an id that is a uuid'}. It has: #{has.sort.join(', ').presence || 'no such table'}. " \
                "Send Claude this message; the names go in Import::V1::AboutCoaches::COLUMNS.")
        end
      end

      # v1 table => what is read from it => the names the column may have.
      COLUMNS = {
        "reviews" => { coach: %w[reviewable_id], person: %w[author_id user_id], stars: %w[rating], words: %w[comment content body],
                       made: %w[created_at], changed: %w[updated_at] },
        "favorites" => { coach: %w[favoritable_id], person: %w[user_id], made: %w[created_at] },
        "categorizations" => { coach: %w[categorizable_id], tag: %w[category_id] },
        "categories" => { tag: %w[name title] },
        "experiences" => { coach: %w[experienceable_id], owner: %w[experienceable_type], kind: %w[resource], words: %w[description], made: %w[created_at] },
        "achievements" => {}
      }.freeze

      HEADINGS = { "playing" => "Playing experience:", "coaching" => "Coaching experience:" }.freeze
      OTHER_HEADING = "Experience:".freeze

      # columns: what a test puts in place of the real names.
      def initialize(columns: COLUMNS)
        @columns = columns
      end

      def call(report)
        @now = Time.current
        @report = report
        @profiles = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        @logins = V1Import.where(v1_table: "users", v2_table: "users").pluck(:v1_id, :v2_id).to_h
        @own = CoachProfile.where(id: @profiles.values).pluck(:user_id, :id).to_set
        reviews
        favourites
        tags
        experiences
        bullet_points
      end

      # Every experience text in v1, by its id: what the go or no-go check looks for in v2 (Checks).
      def experience_words = columns("experiences") ? select("experiences").to_h { [ _1["id"], _1["words"].to_s.strip ] } : {}

      private

      def reviews
        read("reviews", "reviews") do |rows|
          cut = 0
          skipped = rows.to_h { [ _1["id"], not_between(_1) || ("no_stars" unless Review::STARS.cover?(stars(_1))) ] }.compact
          written, same = one_each(rows.sort_by { [ _1["changed"], _1["id"] ] }.reverse, skipped) do |row, ids|
            words = row["words"].to_s.strip
            cut += 1 if words.length > Review::WORDS_MAX
            { **ids, stars: stars(row), words: words.truncate(Review::WORDS_MAX, separator: " ", omission: "…").presence,
              created_at: row["made"], updated_at: row["changed"] }
          end
          Review.insert_all!(written.values.map { |row| row.except(:person_id).merge(author_id: row[:person_id]) }) if written.any?
          [ written, same, skipped, { "words_cut" => cut } ]
        end
      end

      def favourites
        read("favorites", "favourites") do |rows|
          skipped = rows.to_h { [ _1["id"], not_between(_1) ] }.compact
          written, same = one_each(rows.sort_by { [ _1["made"], _1["id"] ] }, skipped) { |row, ids| { **ids, created_at: row["made"] } }
          Favourite.insert_all!(written.values.map { |row| row.except(:person_id).merge(user_id: row[:person_id]) }) if written.any?
          [ written, same, skipped, {} ]
        end
      end

      def tags
        read("categorizations", "coach_profiles", needs: "categories") do |rows|
          names = select("categories").to_h { [ _1["id"], _1["tag"].to_s.parameterize.underscore ] }
          skipped = rows.to_h do |row|
            [ row["id"], if !@profiles.key?(row["coach"]) then "coach_not_moved"
                         elsif !CoachProfile::TAGS.key?(names[row["tag"]]) then "not_a_v2_tag"
                         end ]
          end.compact
          kept = rows.reject { skipped.key?(_1["id"]) }
          kept.group_by { @profiles[_1["coach"]] }.each do |profile_id, list|
            picked = list.map { names[_1["tag"]] }
            CoachProfile.where(id: profile_id).update_all(tags: CoachProfile::TAGS.keys & picked)
          end
          [ kept.to_h { [ _1["id"], { id: @profiles[_1["coach"]] } ] }, {}, skipped, {} ]
        end
      end

      def experiences
        raise ColumnsNotAsExpected.new("experiences", @columns.fetch("experiences"), Source.columns("experiences").keys) unless columns("experiences")

        read("experiences", "coach_profiles") do |rows|
          skipped = rows.to_h { [ _1["id"], ("coach_not_moved" unless @profiles.key?(_1["coach"])) || ("no_text" if _1["words"].blank?) ] }.compact
          kept = rows.reject { skipped.key?(_1["id"]) }
          kept.group_by { @profiles[_1["coach"]] }.each do |profile_id, list|
            profile = CoachProfile.where(id: profile_id)
            profile.update_all(bio: [ profile.pick(:bio), *experience_parts(list) ].compact.join("\n\n"))
          end
          other = kept.select { heading(_1) == OTHER_HEADING }
          owned = rows.reject { _1["owner"] == "Coach" }
          notes = { "kind_not_playing_or_coaching" => other.size, **words_of("kind", other), "owner_not_a_coach" => owned.size, **words_of("owner", owned) }
          [ kept.to_h { [ _1["id"], { id: @profiles[_1["coach"]] } ] }, {}, skipped, notes ]
        end
      end

      # One part for each heading: the heading, then each text on a line of its own, oldest first.
      def experience_parts(list)
        by_heading = list.sort_by { [ _1["made"], _1["id"] ] }.group_by { heading(_1) }
        [ *HEADINGS.values, OTHER_HEADING ].filter_map { |heading| [ heading, *by_heading[heading].map { _1["words"].strip } ].join("\n") if by_heading[heading] }
      end

      # "kind_2" => 91: v1's own words for what v2 didn't expect, so that Claude can name them here. Only a short one that
      # two coaches have: any other could be what a person typed, which the report never shows.
      def words_of(what, rows)
        rows.group_by { _1[what].to_s.presence || "empty" }
            .select { |word, those| word.match?(/\A[\w: "-]{1,30}\z/) && those.pluck("coach").uniq.many? }
            .max_by(5) { |_, those| those.size }.to_h { |word, those| [ "#{what}_#{word}", those.size ] }
      end

      def heading(row) = HEADINGS.find { |kind, _| row["kind"].to_s.downcase.include?(kind) }&.last || OTHER_HEADING

      def bullet_points
        read("achievements", nil) { |rows| [ {}, {}, rows.to_h { [ _1["id"], "v2_packages_have_no_text" ] }, {} ] }
      end

      # Reads one v1 table, records where each of its rows went and counts them. The block writes them and gives
      # back v1 id => the row written, v1 id => the row it was joined to, v1 id => why it was left out, and notes.
      # needs: another v1 table the block reads.
      def read(v1_table, v2_table, needs: v1_table)
        unless columns(v1_table) && columns(needs)
          left = Source.columns(v1_table).any? ? Source.rows("SELECT count(*) AS n FROM #{v1_table}").first["n"] : 0
          return @report.add(v1_table, in_v1: left, written: 0, skipped: { "v1_columns_not_as_expected" => left })
        end

        rows = select(v1_table)
        written, same, skipped, notes = yield rows
        records = (written.transform_values { _1[:id] }.merge(same)).map { |v1_id, v2_id| { v1_table:, v1_id:, v2_table:, v2_id:, skip_reason: nil, created_at: @now } } +
                  skipped.map { |v1_id, reason| { v1_table:, v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, created_at: @now } }
        records.each_slice(1000) { V1Import.insert_all!(_1) }
        @report.add(v1_table, in_v1: rows.size, written: written.size, skipped: skipped.values.tally,
                              joined: { "same_person_and_coach" => same.size }.reject { |_, n| n.zero? }, notes: notes.reject { |_, n| n.zero? })
      end

      # What is read => its column's name in v1; nil when the table, its uuid id or one of the columns isn't there.
      def columns(v1_table)
        there = Source.columns(v1_table)
        found = @columns.fetch(v1_table).transform_values { |names| names.find { there.key?(_1) } }
        found if there["id"] == "uuid" && found.values.all?
      end

      def select(v1_table)
        Source.rows("SELECT #{[ 'id', *columns(v1_table).map { |as, column| "#{column} AS #{as}" } ].join(', ')} FROM #{v1_table} ORDER BY id")
      end

      # Why a review or a favourite isn't between a moved person and another moved coach; nil when it is.
      def not_between(row)
        if !@profiles.key?(row["coach"]) then "coach_not_moved"
        elsif !@logins.key?(row["person"]) then "person_not_moved"
        elsif @own.include?([ @logins[row["person"]], @profiles[row["coach"]] ]) then "about_themselves"
        end
      end

      # The first row of each person and coach, made by the block; the later ones => the id it was given.
      def one_each(rows, skipped)
        first = {}
        same = {}
        written = {}
        rows.each do |row|
          next if skipped.key?(row["id"])

          pair = { coach_profile_id: @profiles[row["coach"]], person_id: @logins[row["person"]] }
          next same[row["id"]] = first[pair] if first.key?(pair)

          written[row["id"]] = yield(row, { id: (first[pair] = SecureRandom.uuid), **pair })
        end
        [ written, same ]
      end

      def stars(row) = row["stars"].to_f.round
    end
  end
end
