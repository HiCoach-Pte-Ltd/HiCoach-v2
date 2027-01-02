module Student
  module App
    # Booking in the app (piece A6): hicoach.app's booking page (BookingPage), its custom time
    # (CustomTimePage) and its details step as JSON, with the drawings' words where the app's screens
    # differ ("Repeat every week" and the weekly question). Every amount and sentence is written here
    # or in those pages; the app shows them as given.
    module Booking
      REPEAT_LABEL = "Repeat every week".freeze
      # The button for a lesson to pay for: hicoach.app's card page, which the app opens as its own "Your card" (piece A5).
      CARD_BUTTONS = { owes: "Your card" }.freeze
      # Under the promo code's box: a time is always picked by then, unlike on hicoach.app's page.
      PROMO_HINT = "What it takes off shows above the button.".freeze

      # The booking screen for one coach at one length.
      def self.screen(page)
        { coach: coach(page), **reviews(page), reviews_heading: BookingPage::REVIEWS_HEADING, all_reviews_label: BookingPage::ALL_REVIEWS_LABEL,
          price_lines: page.price_lines, credit_lines: page.credit_lines, **state(page), **classes(page),
          packages: page.packages_label&.then { { label: _1, api_path: "/api/v1/student/coaches/#{page.coach.slug}/packages" } },
          length_label: page.length_label,
          lengths: Requests::Book::LENGTHS.map { { minutes: _1, label: Copy.duration(_1), current: _1 == page.length } },
          length_price_lines: page.length_price_lines,
          suggested: page.suggested.presence&.then { |starts| { label: BookingPage::SUGGESTED_LABEL, starts: starts.map { start(_1) } } },
          steps: page.steps, days: page.free_days.map { day(_1) }, none_line: (page.none_line unless page.any_free?),
          busy_label: BookingPage::BUSY_WORDS, busy_line: (page.busy_line if page.my_calendar?),
          custom_label: (page.custom_label if page.custom_times?), max_times: page.max_times,
          sports: page.choose_sport? ? page.sports.map { |id, label| { id: id, label: label } } : [],
          class_label: (page.class_label if page.class_choices.any?),
          class_choices: page.class_choices.map { |value, label| { value: value, label: label } },
          class_lines: page.class_choices.any? ? [ *page.class_price_lines, page.class_line ] : [],
          who_label: page.who_label, people: page.people.map { |id, name| { id: id, name: name } },
          new_child: { name_label: page.child_name_label, name_max: page.child_name_max, year_label: page.child_year_label,
                       years: page.birth_years },
          repeat_label: REPEAT_LABEL,
          rows: { place: page.place_row, court: page.court_row, note: page.note_row },
          place: { unset: page.place_unset, needed: page.place_needed, label: page.place_label, hint: page.place_hint, class_hint: page.place_class_hint,
                   search: page.place_search?, placeholder: page.place_placeholder, charge_hint: page.place_charge_hint,
                   max: page.place_max, detail_label: page.detail_label, detail_placeholder: page.detail_placeholder,
                   detail_max: page.detail_max },
          court: { unset: page.court_unset, question: page.court_question,
                   choices: page.court_choices.map { |value, label| { value: value, label: label } } },
          title: { label: page.title_label, hint: page.title_hint, max: page.title_max },
          note: { unset: page.note_unset, label: page.note_label, max: page.note_max },
          promo: promo(page), money_line: page.money_line, weather_line: page.weather_line, card_line: page.card_line, button: page.button, sending_label: page.asking_sending }
      end

      # The coach's packages on offer (PackageLinks::Offered), which the screen's "Buy a package" opens, as
      # hicoach.app/daniel-reyes/packages lists them. state: open, or stopped or none with line saying why there
      # is nothing to pick. Each package's api_path is POSTed to pick it; the answer's code opens the app's
      # package screen (PackageLinkScreen), where it is bought.
      def self.packages(offered)
        open = offered.state == :open
        { state: offered.state.to_s, title: offered.heading, line: offered.line,
          coach: { slug: offered.coach.slug, name: offered.coach_name, first_name: offered.coach_first_name, photo_url: offered.coach_photo_url },
          packages: (open ? offered.offers : []).map do |offer|
            { id: offer.id, title: offer.title, rows: offer.rows.map { |label, value| { label: label, value: value } }, deal: offer.deal,
              button: offer.button, api_path: "/api/v1/student/coaches/#{offered.coach.slug}/packages/#{offer.id}/pick" }
          end,
          book_button: (offered.book_button if offered.state == :none),
          help: ({ label: WhatsappNumber::MESSAGE_HICOACH, url: WhatsappNumber.hicoach_url } if offered.state == :stopped) }
      end

      # The custom time: the three lists and what the time picked is.
      def self.custom(page)
        choices = ->(list) { list.map { { value: _1.value, label: _1.label, current: _1.current } } }
        { title: page.title, with_line: page.with_line, day_label: page.day_label, starts_label: page.starts_label,
          ends_label: page.ends_label, days: choices.(page.days), starts: choices.(page.starts), ends: choices.(page.ends),
          time: page.time.params, answer: page.answer.to_s, free: page.free?, said_line: page.said_line, span: page.span,
          price_lines: page.price_lines, next_label: page.next_label }
      end

      # The details step for the request as it stands: the money line, the heading, and the weekly
      # question asked before sending when "Repeat every week" is off (null with it on, for a custom
      # time, for one another weekly lesson or class has in later weeks, or while the request would be refused). promo_line is what a promo code typed would take off, or
      # why it can't be used (null with no code, or no time picked); promo_refusal is that sentence only when it can't.
      # shown_cents is what the card pays as this says it, which the app sends back with the request; the weekly
      # question has its own, for a yes. shown is the same for the coach's rules said here and in that question. card_line and steps are
      # the screen's for this request: with no card saved, whether one is needed depends on what credit pays.
      def self.details(page, book, repeat:, custom:, class_size:)
        asked = book.asked
        money_line = page.request_money_line(book)
        card = { weather_line: page.weather_line(book.class? ? "class" : "lesson"), card_line: page.card_line(book), steps: page.steps(book) }
        promo = book.promo_said
        card.merge!(promo_line: promo&.line, promo_refusal: promo&.refusal, shown: Requests::Book.shown(page.coach))
        return { money_line: money_line, **card, shown_cents: nil, title: nil, line: nil, weekly: nil } unless asked

        runs = asked.runs
        minutes = ((runs.first.last - runs.first.first) / 60).round
        size = Requests::Book.class_sizes(asked.coach_sport).find { _1.to_s == class_size.to_s }
        price = Copy.money(Requests::Book.price_cents(asked.coach_sport, minutes)) unless size
        on_credit = page.weekly_credit_line(book)
        what = "#{Copy.duration(minutes)} of #{asked.coach_sport.sport.name.downcase} with #{page.coach_first_name}"
        { money_line: money_line, **card, shown_cents: book.shown_cents,
          title: runs.one? ? Copy.day_time(runs.first.first) : "#{runs.size} lessons",
          line: "#{what}, #{size ? "a group class of up to #{size}" : "#{price}#{' each' unless runs.one?}"}",
          weekly: (weekly(page, runs, size ? "class" : "lesson", (price unless on_credit), [ on_credit, book.promo_line_if_weekly, page.weekly_renewal_line(book) ], book.late_to_cancel)
                     .merge(shown_cents: book.weekly_lesson_cents, first_time: page.first_time?) unless repeat || custom || book.weekly_taken) }
      end

      # What the app shows once the request is sent: the website's green tick (sent; its steps are the screen's) and
      # the older notice, what was made, the lesson's
      # screen when it is one lesson, the hold the bank wants approved, and the
      # calendar card after a first booking (slice 9, choice 15).
      def self.sent(result, coach_profile, user, now:)
        made = result.lessons + result.series
        lesson = (LessonPage.new(result.lessons.first, user, now: now) if result.lessons.one?)
        { notice: BookingPage.sent_notice(coach_profile, made, weekly: result.series.any?),
          sent: BookingPage.sent(coach_profile, made, weekly: result.series.any?, card: false).slice("title", "line"),
          lesson_ids: result.lessons.map(&:id), weekly_request_ids: result.series.map(&:id),
          lesson: lesson && LessonScreen.new(lesson, user, now: now).call, approve: result.approve&.then { approve(_1, user, now: now) },
          calendar_offer: CalendarPage.app_offer(user, made) }
      end

      # The lesson whose hold the bank wants to approve with the person: its line, and hicoach.app's page for
      # it, which comes back to the lesson's page (the app opens its approval screen for lesson_id). Another time for
      # a skipped week answers the same; there the hold is on the weekly lesson's payer, so the other parent gets the
      # line with no page (nil).
      # What "Your card" says for a request that only waits for a card: the app sends it again once one is saved.
      # none_line: in place of the card screen's own.
      def self.asking(page, book, weekly:, card:)
        { steps: page.steps(book), line: page.asking_line, none_line: card.none_line(credit_with: page.credit_with(book)), times: page.asking_times(book.asked, weekly: weekly),
          money_line: [ book.promo_line, page.weekly_price_line(book), page.request_money_line(book) ].compact.join(" "), shown_cents: page.asking_shown_cents(book) }
      end

      def self.approve(held, user, now:)
        page = LessonPage.new(held, user, now: now)
        { lesson_id: held.id, line: page.approve_booking_line,
          web_url: (WebAddress.url("account/pay/#{held.id}?#{{ return_to: "/home/lessons/#{held.id}" }.to_query}") unless page.other_payer) }
      end

      # hicoach.app's "Your card", which comes back to the coach's booking page.
      def self.card_url(coach_profile) = WebAddress.url("account/card?return_to=/#{coach_profile.slug}")

      # What a booking screen's state refuses with, for what can only be asked while the person can
      # book (the custom time, the details step, the place): Book's own codes. Raises Requests::Refused.
      REFUSALS = { closed: %w[book_closed book_closed], stopped: %w[account_stopped account_stopped],
                   owes: %w[payment_owed book_payment_owed], card: %w[card_needed book_card_needed] }.freeze

      def self.check_open!(page)
        code, key = REFUSALS[page.state]
        raise Requests::Refused.new(code, Copy.refusal(key)) if code
      end

      # favourite: whether the login keeps the coach in "Your favourites" (slice 11, piece 7), for the app's heart;
      # heart_label: its name for a screen reader, which says what pressing it does; heart: whether the screen
      # shows it (slice 11, piece 8): while the coach can be added, or to take away one already kept.
      # about: what the coach wrote about themselves, under about_heading; both nil when they wrote nothing.
      # message_label: "Message Daniel", which opens the chat with the coach. reply_line: BookingPage#coach_line, the lessons
      # taught too, under the name the app already reads.
      def self.coach(page)
        coach = page.coach
        video_url = page.video_url
        { id: coach.id, slug: coach.slug, name: page.coach_name, first_name: page.coach_first_name, photo_url: page.coach_photo_url,
          video_url: video_url, video_label: (page.video_label if video_url),
          verified: page.verified?, badge: page.badge&.to_h, tags: page.tag_labels,
          about_heading: (page.about_heading if page.about), about: page.about,
          favourite: page.favourite?, heart_label: Favourites.heart_label(page.coach_name, page.favourite?), heart: page.heart?,
          message_label: page.message_label, reply_line: page.coach_line }
      end

      # The coach's rating and the newest reviews that show, as on the booking page (slice 11, piece 5; the
      # app shows them from piece 6a). all_reviews_count: how many show in all. The all-reviews screen
      # (ReviewScreen.all) answers with the same. report: the words of the two report sheets (Student::Reports).
      def self.reviews(page)
        rating = page.rating
        { rating: { line: rating.line, spoken: rating.spoken, average: rating.average_text, count: rating.count },
          reviews: page.reviews.map { |review| review.to_h.merge(page.reports.review_json(review.id)) }, all_reviews_count: rating.count,
          report: page.reports.words }
      end

      # The coach's "Anyone" classes, as on hicoach.app's booking page: the first classes_shown of them show, the
      # rest behind more_classes_label. One on a phone, so the times stay on the first screen.
      CLASSES_SHOWN = 1

      def self.classes(page)
        { classes_heading: BookingPage::CLASSES_HEADING, classes: page.classes.map(&:row), classes_shown: CLASSES_SHOWN,
          more_classes_label: page.more_classes_label(CLASSES_SHOWN) }
      end

      # state: open, closed, stopped or owes (a lesson unpaid). state_line says why the times can't be asked for;
      # for owes, web_label and web_url open hicoach.app's card page, and for stopped, HiCoach's WhatsApp chat.
      # With no card yet the times are asked for as usual, and sending is refused with card_needed, unless credit pays
      # for all of it.
      def self.state(page)
        state = page.state
        line = { closed: page.closed_line, stopped: page.stopped_line, owes: page.owes_line }[state]
        label, url =
          if state == :stopped then [ WhatsappNumber::MESSAGE_HICOACH, WhatsappNumber.hicoach_url ]
          elsif CARD_BUTTONS.key?(state) then [ CARD_BUTTONS[state], card_url(page.coach) ]
          end
        { state: state.to_s, state_line: line, web_label: label, web_url: url }
      end

      # The "Promo code" row of the details step, in the booking page's words; nil unless a code can be used
      # with this coach, their own or HiCoach's, as on hicoach.app (slice 11, piece 14).
      def self.promo(page)
        return unless page.promo_row?

        { row: page.promo_row, unset: page.promo_unset, label: page.promo_label, hint: PROMO_HINT, max: page.promo_max }
      end

      def self.day(day)
        { date: day.id.delete_prefix("day-"), name: day.name, number: day.number, label: day.label, free: day.free,
          parts: day.parts.map do |part|
            { name: part.name, starts: part.starts.map { start(_1) } }
          end }
      end

      def self.start(start)
        { label: start.label, starts_at: start.value, ends_at: Time.zone.at(start.to).iso8601, free: start.free,
          span: start.span, taken_line: start.taken_line, busy: start.busy }
      end

      # "Make this a weekly lesson?", naming each time and how to cancel (spec, "Student screens in the
      # phone app": asked about a weekly lesson), or "Make this a weekly class?" for a group class, which has no
      # price of its own. price: nil then, and when the line about credit names it.
      # promo: what the promo code typed takes off a weekly lesson. late: how many of the first lessons can't be
      # cancelled free any more. first_time, beside it: the app's green button is then no_label (question D89).
      def self.weekly(page, runs, noun, price, money_lines, late)
        weeks = Requests::Book.once_a_week(runs)
        { question: weeks.one? ? "Make this a weekly #{noun}?" : "Make these weekly #{noun.pluralize}?",
          lines: [ *weeks.map { |from, to| "Every #{from.strftime('%A')}, #{Copy.times(from, to)}, with #{page.coach_first_name}#{", at #{price} a lesson" if price}." }, *money_lines,
                   late.zero? ? "Each #{noun} is free to cancel until #{page.window_line}." : page.cancel_line(late, noun: noun) ].compact,
          yes_label: REPEAT_LABEL, no_label: runs.one? ? "Just this #{noun}" : "Just these #{noun.pluralize}" }
      end
      private_class_method :coach, :classes, :state, :promo, :day, :start, :weekly
    end
  end
end
