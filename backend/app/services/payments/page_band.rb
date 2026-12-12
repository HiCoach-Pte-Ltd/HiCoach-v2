module Payments
  # The page where a student pays (web/payments; the student pages' look, piece 6b): the coach's photo and name
  # in the Ink band, what is paid for under it ("Tennis lesson", or the class's name), then the fact rows.
  # Included by Approval (and so ClassApproval) and MonthApproval, which give occasion, when_line, learner_name,
  # amount_cents and reason, and the page's sentences (title, money_line, deadline_line, button_label).
  module PageBand
    def coach_name = occasion.coach_profile.user.name
    def coach_photo_url = occasion.coach_profile.photo_link
    def about = coach_name
    def who_line = occasion.is_a?(GroupClass) ? occasion.shown_title : Coach::LessonDetailLines.title(occasion)

    def rows
      [ [ "When", when_line ], ([ "For", learner_name ] if learner_name),
        ([ "Amount", Copy.money(amount_cents) ] if reason) ].compact
    end
  end
end
