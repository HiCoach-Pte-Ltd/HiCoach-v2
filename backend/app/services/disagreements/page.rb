module Disagreements
  # What one side sees of a disagreement about a lesson, on the student's lesson page and on the
  # coach's lesson screen, and the form they write in. Every sentence is written here.
  class Page
    Message = Data.define(:label, :text)

    TITLE = "Disagreement".freeze
    FORM_TITLE = "Disagree about this lesson".freeze
    ANSWER_TITLE = "Your side".freeze
    FIELD = "What happened?".freeze

    # side: "student" or "coach"; viewer: the login looking.
    def initialize(lesson, side:, viewer:, now:)
      @lesson = lesson
      @side = side
      @viewer = viewer
      @now = now
      @disagreement = lesson.disagreement
    end

    def any? = !@disagreement.nil?
    def writable? = Disagreements.writable?(@lesson, side: @side, now: @now)
    def answering? = any?

    # Who wrote what, and HiCoach's decision, oldest first.
    def messages
      [ message(@disagreement.opened_by, @disagreement.reason),
        (message(@disagreement.replied_by, @disagreement.reply) if @disagreement.replied_at),
        (Message.new(label: "HiCoach wrote", text: @disagreement.decision) if @disagreement.decided?) ].compact
    end

    # Where it stands: "Lisa disagrees about this lesson. Send your side, then HiCoach decides. Your
    # pay for it waits until then."
    def line
      return "HiCoach looked into it and the lesson stays as it is." if @disagreement.decided?

      [ standing, ("Your pay for it waits until then." if @side == "coach" && pay_waits?) ].compact.join(" ")
    end

    # The button that opens the form, or the form's title: for disagreeing, or for answering.
    def open_label = answering? ? "Send your side" : "Disagree"
    def form_title = answering? ? ANSWER_TITLE : FORM_TITLE

    def form_lines
      if answering?
        [ "#{other_name} sees what you write. HiCoach then decides with both sides, and you're both told.", "You can send this once." ]
      else
        [ "Say what's wrong with how this lesson was recorded or charged. #{other_name} sees what you write and can answer. " \
          "HiCoach then decides, and you're both told.",
          "You can send this once, until #{Copy.day_time(Disagreements.until(@lesson))}." ]
      end
    end

    # After the words are sent.
    def sent_line = "Sent. #{other_name} is told, and HiCoach looks into it."

    private

    def message(person, text)
      Message.new(label: "#{person.id == @viewer.id ? 'You' : Copy.first_name(person.name)} wrote", text: text)
    end

    def standing
      if @disagreement.replied_at then "HiCoach has both sides and decides next."
      elsif @disagreement.waits_for?(@side)
        "#{Copy.first_name(@disagreement.opened_by.name)} disagrees about this lesson. Send your side, then HiCoach decides."
      else "#{other_name} is told and can send their side. Then HiCoach decides."
      end
    end

    # The other side, by first name: the coach, or the parent who wrote, else who pays.
    def other_name
      return Copy.first_name(@lesson.coach_profile.user.name) if @side == "student"

      writer = @disagreement&.opened_by if @disagreement&.side == "student"
      Copy.first_name((writer || @lesson.payer || @lesson.learner).name)
    end

    def pay_waits? = CoachEarning.where(lesson_id: @lesson.id, card_dispute_id: nil).sum(:amount_cents).positive?
  end
end
