# The coach not showing up for a lesson (spec, "Weather reports, coach no-show and contests", Joshua,
# 10 Dec 2026): the student reports it (NoShows::Report) or takes the report back (TakeBack), the
# coach answers (Answer), and one left unanswered is settled for the student (AcceptUnanswered). So for a
# student's place in a group class: subject is the Lesson or the GroupClassPlace.
module NoShows
  # Whether a report on the subject waits for the coach. Until it is settled it isn't charged. On a
  # lesson, no weather is reported and no credit is given back meanwhile either. In a class, any student's
  # report: it decides whether anybody pays.
  def self.waiting?(subject)
    return NoShowReport.waiting.about(subject).exists? if subject.is_a?(Lesson)

    NoShowReport.waiting.exists?(group_class_place: subject.group_class.places)
  end

  def self.not_reportable(subject)
    Copy.refusal(subject.is_a?(Lesson) ? "no_show_not_reportable" : "class_no_show_not_reportable")
  end

  # What a notice about the report says it is about: Notify.record's lesson, or the class place's data.
  def self.notify(user, kind, subject, data = {})
    lesson = subject if subject.is_a?(Lesson)
    Notify.record(user: user, kind: kind, lesson: lesson, data: lesson ? data : GroupClasses.place_data(subject).merge(data))
  end
end
