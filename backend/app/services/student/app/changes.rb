module Student
  module App
    # Changing a lesson in the app (piece A4): hicoach.app's pages and cards (CancelPage, MovePage,
    # RequestCard, OwnRequestCard) as JSON, word for word, so the app and the website say the same.
    module Changes
      # What a lesson's screen can do now: each button's words, or nil when it isn't offered.
      def self.buttons(page)
        { message: (LessonPage::MESSAGE_LABEL if page.chat_path), coach_page: (page.coach_page_label if page.coach_page_path),
          move: (LessonPage::MOVE_LABEL if page.move_path),
          cancel: (LessonPage::CANCEL_LABEL if page.cancel_path), take_back: (LessonPage::TAKE_BACK_LABEL if page.take_back_path), no_moves_line: page.no_moves_line }
      end

      # "Pick another time" for a request that came to nothing, with the app's booking screen it opens, or for a
      # skipped week (week: SkippedWeeks::Week), with the screen that picks its time; or nil.
      def self.other_times(page, week: nil)
        query = page.other_times_query
        address = if query then "/my/coaches/#{page.coach.slug}/book?#{query}"
        elsif week then "/my/weeks/#{week.id}"
        end
        { label: BookingPage::OTHER_TIMES_LABEL, address: address } if address
      end

      # The coach's request to move the lesson, for the login to answer; or nil.
      def self.coach_request(card)
        return unless card

        { id: card.request.id, title: card.title, lines: card.lines, decline_label: card.decline_label,
          choices: card.choices.map { { starts_at: _1.starts_at, shown: _1.shown, free: _1.free, label: _1.free ? card.accept_label(_1) : card.gone_line(_1) } } }
      end

      # The login's (or the other parent's) own request to move the lesson; or nil.
      def self.own_request(card)
        return unless card

        { id: card.request.id, title: card.title, lines: card.lines, take_back_label: card.take_back_label }
      end

      # The cancel sheet. A lesson of a weekly lesson first asks what to cancel (scope_question and its choices);
      # the rest is null until a scope is sent.
      def self.cancel_sheet(page)
        asking = page.ask_scope?
        { scope: page.scope, keep_label: page.keep_label,
          scope_question: (page.scope_question if asking),
          scope_choices: asking ? page.scope_choices.map { |scope, label| { scope: scope, label: label } } : [],
          question: (page.question unless asking), intro_lines: asking ? [] : page.intro_lines,
          lines: page.lines.map { { when: _1.when_line, cost: _1.cost_line, charged: _1.charged } },
          note_label: (page.note_label unless asking), note_max: page.note_max, button: (page.button unless asking),
          shown_cost: (page.shown_cost unless asking) }
      end

      # Also a skipped week's (SkippedWeekScreen). busy_label: "Busy for you", or nil.
      def self.day(label, slots)
        { label: label, slots: slots.map { { label: _1.label, value: _1.value, note: _1.note, busy_label: (BusyTimes::WORDS if _1.busy) } } }
      end

      # The move sheet: what to move (a lesson of a weekly lesson), then until when (scope until), then the
      # coach's free times. Raises Requests::Refused when a change to the weekly lesson can't be asked for now.
      def self.move_sheet(page)
        picking = !page.ask_scope? && !page.ask_until?
        days = picking ? page.days : []
        { scope: page.scope, until_on: page.until_on&.iso8601, title: page.title, keep_label: page.keep_label,
          coach_slug: page.lesson.coach_profile.slug, shown: page.shown,
          scope_choices: page.ask_scope? ? page.scope_choices.map { |scope, label, hint| { scope: scope, label: label, hint: hint } } : [],
          until_hint: (page.until_hint if page.ask_until?), until_label: (page.until_label if page.ask_until?),
          until_choices: page.ask_until? ? page.until_choices.map { |value, label| { value: value, label: label } } : [],
          continue_label: (page.continue_label if page.ask_until?),
          intro_lines: picking && days.any? ? page.intro_lines : [], one_time: page.one_time?,
          busy_line: (page.busy_line if picking), suggested: (day(page.suggested.label, page.suggested.slots) if picking && page.suggested),
          days: days.map { day(_1.label, _1.slots) }, fold: MovePage.fold(days, first: picking ? page.first_shown : 0),
          none_line: (page.none_line if picking && days.empty?), message_label: (page.message_label if picking && days.empty?),
          note_label: (page.note_label if picking && days.any?), note_max: page.note_max, button: (page.button if picking && days.any?) }
      end
    end
  end
end
