module Coach
  # Two of the coach's people whose rows would read the same in a list to pick from: each row says when their last
  # lesson was, so that the coach doesn't pick the other one.
  module SameName
    # rows as a list sends them, each with a :line (or nil) under the name and the id that by names (:learner_id or
    # :payer_id). A row is another's double when the block gives the same words for both.
    def self.tell_apart(rows, coach, by:, now:)
      doubles = rows.group_by { |row| yield(row).map { _1.to_s.downcase } }.values.select(&:many?).flatten
      return rows if doubles.empty?

      last = last_lessons(coach, by, doubles.map { _1[by] }, now)
      doubles.each do |row|
        said = last[row[by]] ? "last lesson #{Copy.past_day(last[row[by]], now)}" : "no lessons yet"
        row[:line] = row[:line] ? "#{row[:line]} · #{said}" : said.upcase_first
      end
      rows
    end

    # { learner or payer id => the start of the last lesson or group class taught }
    def self.last_lessons(coach, by, ids, now)
      lessons = Lesson.where(coach_profile: coach, by => ids, status: "completed").group(by).maximum(:starts_at)
      classes = StudentClasses.taught(coach, nil, now).where(by => ids).group(by).maximum("group_classes.starts_at")
      lessons.merge(classes) { |_id, lesson, group_class| [ lesson, group_class ].max }
    end
    private_class_method :last_lessons
  end
end
