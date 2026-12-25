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
        nouns = children.map { _1["title"] ? "class" : "lesson" }.uniq.map { many ? _1.pluralize : _1 }
        whose_lessons = "#{children.map { "#{Family.first_name(_1['name'], user)}'s" }.uniq.to_sentence} #{nouns.to_sentence}"
        title = case change
        when "booked" then "#{whose_lessons} #{many ? 'are' : 'is'} booked"
        when "moved" then "#{whose_lessons} moved"
        when "cancelled" then "#{whose_lessons} #{many ? 'are' : 'is'} cancelled"
        when "back" then "#{whose_lessons} #{many ? 'are' : 'is'} on again"
        when "place" then @data["called_off"] ? "#{whose_lessons}: the change is off" : "New place for #{whose_lessons}"
        end
        skipped = Array(@data["skipped_dates"]).map { Copy.day(Date.iso8601(_1)) }
        body = [ *children.map { child_line(change, _1) }, ("Skipped: #{skipped.join(', ')}." if skipped.any?), *@data["lines"] ].compact.join(" ")
        address = if group_class then class_screen
        else @lesson ? "/my/lessons/#{@lesson.id}" : "/my/lessons"
        end
        [ title, body, address ]
      end

      def child_line(change, child)
        name, coach = Family.first_name(child["name"], user), Copy.first_name(child["coach"])
        times = child["times"].map { Time.zone.parse(_1) }
        first = times.first
        return class_line(change, child, name, coach, times) if child["title"]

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

      # "Chloe has a place in Beginners' clinic with Daniel on Sat 19 Dec, 9:00 am.", whether the class is off or only
      # the place was given up.
      def class_line(change, child, name, coach, times)
        # What becomes of the class follows in lines (GroupClasses::ChangeTerms).
        return "#{name} has a place in #{child['title']} with #{coach}." if change == "place"

        has = change == "cancelled" ? "no longer has" : "has"
        on = if @data["weekly"] then "every week from #{Copy.day_time(times.first)}"
        elsif times.one? then "on #{Copy.day_time(times.first)}"
        else "on #{times.map { Copy.day(_1) }.uniq.to_sentence}"
        end
        "#{name} #{has} a place in #{child['title']} with #{coach} #{on}."
      end
    end
  end
end
