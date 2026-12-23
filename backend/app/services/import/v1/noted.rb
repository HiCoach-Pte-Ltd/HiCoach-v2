module Import
  module V1
    # Four things a person can read on the old app's own admin pages once it is stopped, and the same four from the copy.
    # v1:check compares v2 with the copy, so it can't see that the copy itself was taken too early or lacks rows. These
    # can (docs/deploy/cutover.md, "The night, in order", step 2). Counts, times and one booking's reference, never a name.
    class Noted
      NEWEST_BOOKING = "SELECT created_at, short_id FROM bookings ORDER BY created_at DESC, id LIMIT 1".freeze
      NEWEST_MESSAGE = "SELECT max(created_at) AS created_at FROM messages".freeze
      PEOPLE = "SELECT count(*) AS n, count(deleted_at) AS gone FROM users".freeze
      BOOKINGS = <<~SQL.freeze
        SELECT count(*) AS n, count(deleted_at) AS gone, count(*) FILTER (WHERE lesson_package_id IS NOT NULL AND deleted_at IS NULL) AS packages FROM bookings
      SQL

      # Whether v1's admin pages count the deleted rows isn't known, so both counts are here.
      def self.lines
        booking, message, people, bookings = [ NEWEST_BOOKING, NEWEST_MESSAGE, PEOPLE, BOOKINGS ].map { Source.rows(_1).first || {} }
        [ "The four numbers in this copy of v1. They must be the same as what was noted from the old app after it stopped:",
          "    newest booking made: #{time(booking['created_at'])}#{" (#{booking['short_id']})" if booking['short_id'].present?}",
          "    newest message: #{time(message['created_at'])}",
          "    people: #{count(people)}",
          "    bookings: #{count(bookings)}#{". Of them packages bought, not lessons: #{bookings['packages']}" if bookings['packages'].to_i.positive?}" ]
      end

      def self.time(at) = at ? at.in_time_zone.then { "#{Copy.day_time(_1)} #{_1.year}" } : "none"
      def self.count(row) = "#{row['n'].to_i - row['gone'].to_i}#{", or #{row['n']} with the deleted ones" if row['gone'].to_i.positive?}"
      private_class_method :time, :count
    end
  end
end
