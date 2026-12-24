module Student
  module App
    # "Approve your payment" as the app shows it (piece A5; spec, "Approving a payment with the bank"):
    # hicoach.app's page for a lesson or for a place in a group class (Payments::Approval, Payments::ClassApproval),
    # every sentence as it writes it. Only whoever pays, or may accept the lesson's link, has one: another parent
    # of the child doesn't. A month of a weekly class isn't in the app (spec: paying monthly dropped, 11 Dec 2026).
    class PaymentScreen
      KINDS = { "lessons" => "lesson", "class_places" => "class_place" }.freeze

      # The approval for this login, or nil when it isn't theirs to pay or is no lesson or place. kind: as the
      # address has it, "lessons" or "class_places".
      def self.find(kind, id, user, now:)
        approval = if kind == "class_places"
          place = GroupClassPlace.includes(:learner, group_class: [ :sport, { coach_profile: :user } ]).find_by(id: id.to_s)
          Payments::ClassApproval.new(place, user, now: now) if place
        else
          lesson = Lesson.includes(:sport, :learner, coach_profile: :user).find_by(id: id.to_s)
          Payments::Approval.new(lesson, user, now: now) if lesson
        end
        approval if approval&.allowed?
      end

      def self.kind(subject) = subject.is_a?(GroupClassPlace) ? "class_place" : "lesson"
      def self.path(subject) = "/api/v1/student/payments/#{KINDS.key(kind(subject))}/#{subject.id}"
      # The same page on hicoach.app.
      def self.web_url(subject) = WebAddress.url("account/pay/#{'class/' if subject.is_a?(GroupClassPlace)}#{subject.id}")

      def initialize(approval)
        @approval = approval
      end

      # With nothing to approve (any more), or while the cards are stopped: nothing_line, and no money_line or button. The app opened in a
      # browser can't show Airwallex's screen: in place of the button it shows browser_line, with web_url.
      def call
        waiting = @approval.offered?
        { kind: self.class.kind(@approval.lesson), id: @approval.lesson.id, title: @approval.title,
          coach: { name: @approval.coach_name, photo_url: @approval.coach_photo_url }, about: @approval.who_line,
          deadline_line: (@approval.deadline_line if waiting), rows: @approval.rows.map { |label, value| { label: label, value: value } },
          nothing_line: (@approval.instead_line unless waiting), money_line: (@approval.money_line if waiting),
          button: (@approval.button_label if waiting), shown_cents: (@approval.amount_cents if waiting), opening_label: Payments::PageBand::OPENING,
          failed_line: Copy.refusal("payment_not_approved"), facts_line: @approval.safe_line, not_now_label: Payments::PageBand::NOT_NOW,
          browser_line: (Payments::PageBand::BROWSER if waiting), web_url: self.class.web_url(@approval.lesson) }
      end
    end
  end
end
