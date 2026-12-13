module Student
  module App
    # Reporting a problem with a lesson (a disagreement), in the app (piece A10, 3): hicoach.app/home/lessons/<id>/disagree
    # and its page for adding files, every sentence and label as Disagreements::Page writes them, with the top of the
    # lesson's own screen (LessonPage) so the app can say which lesson it is. While this side can write it has the form
    # (disagree), with the other side's words and files above it when they wrote first; once this side has written, what
    # was written (disagreement), whether files can still be added, and HiCoach's decision when there is one. The parts
    # are shaped as the coach's lesson details has them (Coach::LessonDetails), with each file's address to open it.
    class DisagreementScreen
      def self.api_path(lesson) = "/api/v1/student/lessons/#{lesson.id}/disagreement"

      # Who wrote what, oldest first, HiCoach's decision last: { label, text, files: [{ id, label, api_path }] }.
      def self.messages(page, lesson)
        page.messages.map do |message|
          { label: message.label, text: message.text,
            files: message.files.map { |file| file.merge(api_path: "#{api_path(lesson)}/files/#{file[:id]}") } }
        end
      end

      # What the lesson's screen shows of a disagreement, as hicoach.app's lesson page does; nil when nobody wrote.
      def self.box(page, lesson)
        { title: Disagreements::Page::TITLE, line: page.line, messages: messages(page, lesson) } if page.any?
      end

      def initialize(lesson, user, now:)
        @lesson = lesson
        @page = Disagreements::Page.new(lesson, side: "student", viewer: user, now: now)
        @lesson_page = LessonPage.new(lesson, user, now: now)
      end

      def call
        coach = @lesson_page.coach
        written = disagreement
        form = disagree
        { id: @lesson.id, when: @lesson_page.heading, about: @lesson_page.about, who: @lesson_page.who_line,
          coach: { id: coach.id, slug: coach.slug, name: @lesson_page.coach_name, first_name: @lesson_page.coach_first_name,
                   photo_url: @lesson_page.coach_photo_url },
          disagreement: written, disagree: form, files_api_path: "#{self.class.api_path(@lesson)}/files",
          # Sends the form, or the files added to words already sent; nil when nothing more can be sent.
          button: (Disagreements::Page::SEND_LABEL if form || written&.dig(:add_files)), back_label: Disagreements::Page::BACK_LABEL }
      end

      # Refuses (cant_disagree) when there is nothing to show: this side can't write and nobody has. hicoach.app's
      # page goes back to the lesson instead.
      def self.check_open!(lesson, now:)
        Disagreements::Page.check_writable!(lesson, side: "student", now: now) unless lesson.disagreement
      end

      # What the app shows once the words are sent or files added: hicoach.app's notice and the lesson's page as GET
      # /api/v1/student/lessons/:id.
      def self.done(lesson, user, notice:, now:)
        lesson = LessonPage.find(user, lesson.id)
        { notice: notice, lesson: LessonScreen.new(LessonPage.new(lesson, user, now: now), user, now: now).call }
      end

      private

      # What was written, and adding files to this side's words until HiCoach decides; nil when nobody wrote.
      def disagreement
        box = self.class.box(@page, @lesson)
        box&.merge(add_files: (@page.files_form unless @page.writable?))
      end

      # The form, while this side can disagree or answer; nil once it can't.
      def disagree
        return unless @page.writable?

        { label: @page.open_label, title: @page.form_title, lines: @page.form_lines, field: Disagreements::Page::FIELD,
          max_length: Disagreement::MAX_LENGTH, files: @page.files_form }
      end
    end
  end
end
