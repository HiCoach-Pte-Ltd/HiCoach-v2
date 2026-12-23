module Push
  class Words
    # What a child's other parent reads when a lesson of the child is booked, moved, cancelled or in another place
    # (::OtherParents). No amount: they don't pay for it.
    module OtherParents
      private

      def child_lesson_changed
        children = @data.fetch("children")
        change = @data.fetch("change")
        many = children.sum { _1["times"].size } > 1 || @data["weekly"]
        whose_lessons = "#{children.map { "#{Copy.first_name(_1['name'])}'s" }.uniq.to_sentence} #{many ? 'lessons' : 'lesson'}"
        title = case change
        when "booked" then "#{whose_lessons} #{many ? 'are' : 'is'} booked"
        when "moved" then "#{whose_lessons} moved"
        when "cancelled" then "#{whose_lessons} #{many ? 'are' : 'is'} cancelled"
        when "back" then "#{whose_lessons} #{many ? 'are' : 'is'} on again"
        when "place" then "New place for #{whose_lessons}"
        end
        skipped = Array(@data["skipped_dates"]).map { Copy.day(Date.iso8601(_1)) }
        body = [ *children.map { child_line(change, _1) }, ("Skipped: #{skipped.join(', ')}." if skipped.any?) ].compact.join(" ")
        [ title, body, @lesson ? "/my/lessons/#{@lesson.id}" : "/my/lessons" ]
      end

      def child_line(change, child)
        name, coach = Copy.first_name(child["name"]), Copy.first_name(child["coach"])
        times = child["times"].map { Time.zone.parse(_1) }
        first = times.first
        lesson = "#{name}'s lesson with #{coach} on #{Copy.day_time(first)}"
        case change
        when "booked"
          return "#{name} has a lesson with #{coach} on #{Copy.day_time(first)}." unless @data["weekly"]

          "#{name} has a weekly lesson with #{coach}, #{Copy.weekday_plural(first.to_date.cwday)} at #{Copy.time(first)}, from #{Copy.day(first)}."
        when "moved" then "#{lesson} moved to #{with_later(Copy.day_time(at('new_starts_at')), @data['scope'], @data['until_on'])}."
        when "place"
          "#{lesson} #{@data['place'] ? "is now at #{@data['place']}" : 'has no place set now'}.#{' The later lessons change with it.' if @data['weekly']}"
        else
          what = change == "back" ? "on again" : "cancelled"
          return "#{name}'s weekly lessons with #{coach} are #{what} from #{Copy.day(first)}." if @data["weekly"]
          return "#{lesson} is #{what}." if times.one?

          "#{name}'s lessons with #{coach} on #{times.map { Copy.day(_1) }.uniq.to_sentence} are #{what}."
        end
      end
    end
  end
end
