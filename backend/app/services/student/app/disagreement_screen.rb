module Student
  module App
    # Reporting a problem with a lesson (a disagreement), in the app (piece A10, 3): hicoach.app/home/lessons/<id>/disagree
    # and its page for adding files, every sentence and label as Disagreements::Page writes them, with the top of the
    # lesson's own screen (LessonPage) so the app can say which lesson it is. While this side can write it has the form
    # (disagree), with the other side's words and files above it when they wrote first; once this side has written, what
    # was written (disagreement), whether files can still be added, and HiCoach's decision when there is one. The parts
    # are shaped as the coach's lesson details has them (Coach::LessonDetails), with each file's address to open it.
    class DisagreementScreen
      def self.for(subject, user, now:) = (subject.is_a?(GroupClassPlace) ? ClassDisagreementScreen : self).new(subject, user, now: now)

      def self.api_path(lesson)
        return "/api/v1/student/group_classes/#{lesson.group_class_id}/disagreements/#{lesson.id}" if lesson.is_a?(GroupClassPlace)

        "/api/v1/student/lessons/#{lesson.id}/disagreement"
      end

      # What the lesson's screen shows of a disagreement, as hicoach.app's lesson page does; nil when nobody wrote.
      # messages: who wrote what, oldest first, HiCoach's decision last: { label, text, files: [{ id, label, api_path }] }.
      def self.box(page, lesson)
        box = page.box or return
        messages = box[:messages].map do |message|
          message.merge(files: message[:files].map { |file| file.merge(api_path: "#{api_path(lesson)}/files/#{file[:id]}") })
        end
        box.except(:add_files).merge(messages: messages)
      end

      def initialize(lesson, user, now:)
        @lesson = lesson
        @user = user
        @now = now
        @page = Disagreements::Page.for(lesson, side: "student", viewer: user, now: now)
      end

      def call
        written = disagreement
        form = @page.form
        { **top, disagreement: written, disagree: form, files_api_path: "#{self.class.api_path(@lesson)}/files",
          # Sends the form, or the files added to words already sent; nil when nothing more can be sent.
          button: (Disagreements::Page::SEND_LABEL if form || written&.dig(:add_files)), back_label: @page.back_label }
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

      def top
        page = LessonPage.new(@lesson, @user, now: @now)
        coach = page.coach
        { id: @lesson.id, when: page.heading, about: page.about, who: page.who_line,
          coach: { id: coach.id, slug: coach.slug, name: page.coach_name, first_name: page.coach_first_name, photo_url: page.coach_photo_url } }
      end

      # What was written, and adding files to this side's words until HiCoach decides; nil when nobody wrote.
      def disagreement
        self.class.box(@page, @lesson)&.merge(add_files: @page.box[:add_files])
      end
    end
  end
end
