module Coach
  # Two of the coach's people whose rows would read the same in a list: each row says when their last lesson was, so that
  # the coach knows which is which, and doesn't pick the other one.
  module SameName
    # rows as a list sends them, each with a :line (or nil) under the name and the id that by names (:learner_id or
    # :payer_id). A row is another's double when the block gives the same words for both. into: the key that says it.
    def self.tell_apart(rows, coach, by:, now:, into: :line)
      doubles = rows.group_by { |row| yield(row).map { _1.to_s.downcase } }.values.select(&:many?).flatten
      return rows if doubles.empty?

      last = last_lessons(coach, by, doubles.map { _1[by] }, now)
      doubles.each do |row|
        said = last[row[by]] ? "last lesson #{Copy.past_day(last[row[by]], now)}" : "no lessons yet"
        row[into] = row[into] ? "#{row[into]} · #{said}" : said.upcase_first
      end
      rows
    end

    # For a ranking of students, whose rows name nobody's id: the same as a :note under the two alike, and no :learner_id.
    def self.in_ranking(rows, coach, now:)
      tell_apart(rows, coach, by: :learner_id, now: now, into: :note) { [ _1[:name] ] }.map { _1.except(:learner_id) }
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
