module Payments
  # Lessons that needed no card when they were booked, because credit (or a promo code) paid for all of them, and that
  # staff then made longer (Admin::ChangeLesson, which keeps what the card paid before and after). Whoever pays may have
  # no card, and Airwallex may never have heard of them.
  #
  # - Made longer before the time its hold is needed by (PlaceHold.deadline): held like any lesson. With no card saved
  #   the payer is asked for one (CardGrace.add_by), and without one the lesson is cancelled at that time.
  # - Made longer after it (late?): never cancelled for that. It is taught, and what isn't paid is owed (CardGrace.paid_at_once?).
  #   Recommended: Claude's choice, 24 Dec 2026, until Joshua answers M179.
  module MadeLonger
    # The changes that did it to a lesson. "This and later lessons" is kept on its first week only, and counts for each
    # week after it, made by then or not, also when credit still paid for that first week.
    CHANGES = <<~SQL.squish.freeze
      FROM lesson_changes c JOIN lessons changed ON changed.id = c.lesson_id
      WHERE (c.was->>'card_cents')::int = 0
        AND ((changed.id = lessons.id AND (c.became->>'card_cents')::int > 0)
          OR (c.scope = 'all_later' AND changed.recurring_series_id = lessons.recurring_series_id
              AND changed.series_usual_starts_at < lessons.series_usual_starts_at
              AND (c.became->>'ends_at')::timestamptz - (c.became->>'starts_at')::timestamptz >
                  (c.was->>'ends_at')::timestamptz - (c.was->>'starts_at')::timestamptz))
    SQL

    def self.lessons = Lesson.where("EXISTS (SELECT 1 #{CHANGES})")

    # When it was made longer, the last time; nil for any other lesson.
    def self.at(lesson) = Lesson.where(id: lesson.id).pick(Arel.sql("(SELECT MAX(c.created_at) #{CHANGES})"))

    def self.late?(lesson)
      at = at(lesson)
      !at.nil? && at >= PlaceHold.deadline(lesson)
    end
  end
end
