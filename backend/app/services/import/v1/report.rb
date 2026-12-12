module Import
  module V1
    # What a run did, in counts only: for each v1 table, how many rows v1 holds, how many were written
    # to v2, how many were joined to a row v2 already had (by code) and how many were left out (by
    # reason code). Notes count rows that were written with something changed or left behind. It never
    # holds a name, an email or any other detail of a person.
    class Report
      # A step's numbers don't add up: a v1 row was neither written, joined nor left out for a reason.
      class Unaccounted < StandardError; end

      Table = Data.define(:in_v1, :written, :joined, :skipped, :notes)

      attr_reader :tables
      # What the rehearsal's contact scrub changed (ContactScrub::Counts); nil when it did not run.
      attr_accessor :contacts

      def initialize(wrote:)
        @wrote = wrote
        @tables = {}
      end

      def wrote? = @wrote

      def add(v1_table, in_v1:, written:, skipped:, joined: {}, notes: {})
        raise Unaccounted, v1_table unless in_v1 == written + joined.values.sum + skipped.values.sum

        @tables[v1_table] = Table.new(in_v1:, written:, joined: joined.sort.to_h, skipped: skipped.sort.to_h, notes: notes.sort.to_h)
      end

      def to_s
        heading = wrote? ? "v1 import: written to v2." : "v1 import: dry run. Nothing was written to v2."
        [ heading, *tables.flat_map { |name, table| lines(name, table) }, *contact_lines ].join("\n")
      end

      private

      def contact_lines
        return [] unless contacts

        changed = wrote? ? "changed" : "would be changed"
        heading = wrote? ? "every email and phone number not on the keep list was replaced or blanked." : "dry run. Nothing was changed."
        [ "", "contact scrub: #{heading}",
          *contacts.columns.map { |name, count| "  #{name}: #{count[:changed]} #{changed}#{", #{count[:kept]} kept" if count[:kept]}" },
          "  keep list: #{contacts.keep_given} given, #{contacts.keep_found} found among the logins" ]
      end

      def lines(name, table)
        written = wrote? ? "written to v2" : "would be written to v2"
        [ "", "#{name}: #{table.in_v1} in v1, #{table.written} #{written}, " \
              "#{table.joined.values.sum} joined to a row v2 already has, #{table.skipped.values.sum} left out",
          *table.joined.map { |code, count| "  joined, #{code}: #{count}" },
          *table.skipped.map { |reason, count| "  left out, #{reason}: #{count}" },
          *table.notes.map { |note, count| "  note, #{note}: #{count}" } ]
      end
    end
  end
end
