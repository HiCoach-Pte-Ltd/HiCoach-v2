# The coach not showing up for a lesson (spec, "Weather reports, coach no-show and contests", Joshua,
# 10 Dec 2026): the student reports it (NoShows::Report) or takes the report back (TakeBack), the
# coach answers (Answer), and one left unanswered is settled for the student (AcceptUnanswered).
module NoShows
  # Whether a report on the lesson waits for the coach. Until it is settled the lesson isn't charged,
  # no weather is reported on it, and no credit is given back for it.
  def self.waiting?(lesson)
    NoShowReport.waiting.exists?(lesson_id: lesson.id)
  end
end
