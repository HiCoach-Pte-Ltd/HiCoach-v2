module Disagreements
  # What one side sees of a disagreement about a lesson, on the student's lesson page and on the
  # coach's lesson screen, and the form they write in. Every sentence is written here.
  class Page
    # files: what that side added, each { id, label } (Files.named).
    Message = Data.define(:label, :text, :files)

    TITLE = "Disagreement".freeze
    FORM_TITLE = "Disagree about this lesson".freeze
    ANSWER_TITLE = "Your side".freeze
    FIELD = "What happened?".freeze
    FILES_LABEL = "Add photos or PDFs".freeze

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
      [ message(@disagreement.opened_by, @disagreement.reason, @disagreement.side),
        (message(@disagreement.replied_by, @disagreement.reply, Disagreement::SIDES.without(@disagreement.side).first) if @disagreement.replied_at),
        (Message.new(label: "HiCoach wrote", text: @disagreement.decision, files: []) if @disagreement.decided?) ].compact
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

    # Adding files: with the words, or to the words this side has sent, until HiCoach decides. nil when
    # it can't add any. { label, line, left, max_bytes }, the same on the web and in the app.
    def files_form
      return unless writable? || Disagreements.files_addable?(@lesson, side: @side)

      left = DisagreementFile::MAX_EACH_SIDE - sent_files(@side).size
      return unless left.positive?

      { label: FILES_LABEL, line: files_line(left), left: left, max_bytes: DisagreementFile::MAX_BYTES }
    end

    # After files are added to words already sent.
    def files_added_line = "Added. #{other_name} is told."

    # After the words are sent.
    def sent_line = "Sent. #{other_name} is told, and HiCoach looks into it."

    private

    def message(person, text, side)
      Message.new(label: "#{person.id == @viewer.id ? 'You' : Copy.first_name(person.name)} wrote", text: text,
                  files: Files.named(sent_files(side)))
    end

    def sent_files(side) = @disagreement ? @disagreement.files.select { _1.side == side } : []

    # "Screenshots work too. Up to 5 files, 10 MB each. Daniel can open them. Once sent, you can't
    # take them back. You can add more until HiCoach decides."
    def files_line(left)
      [ "Screenshots work too.",
        (writable? ? "Up to #{left} files, 10 MB each." : "You can add #{left} more, 10 MB each."),
        "#{other_name} can open them. Once sent, you can't take them back.",
        ("You can add more until HiCoach decides." if writable?) ].compact.join(" ")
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
