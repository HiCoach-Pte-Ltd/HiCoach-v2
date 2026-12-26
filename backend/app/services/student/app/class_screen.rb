module Student
  module App
    # A group class as the app shows it (spec, "Group classes"): hicoach.app's class page (GroupClasses::Page), every
    # sentence as it writes it, for the class the card or its link opens (for a weekly class, that week). state is the page's:
    # open, joined, waiting, full, started, taken or cancelled. join and wait are what the app asks before joining the
    # class or its waiting list, as hicoach.app's forms do. invite is "Bring a friend". Adding a card and the bank's
    # approval carry web_url, hicoach.app's page for it. Paying monthly is left out (spec: dropped, 11 Dec 2026), and
    # so is a learner who pays monthly.
    class ClassScreen
      # The class with this id, or nil when this login may not read it: its family (Family) has a place in it
      # (also one being paid for or given from the waiting list, and one it cancelled late), comes every week
      # to its weekly class, or is on its waiting list; never a class hidden from the login (GroupClasses::Hiding).
      # had: also when the family only had a place in it or a place in line, so that giving it up sent twice
      # can answer as the first time did.
      def self.find(user, id, now:, had: false)
        group_class = GroupClass.includes(:group_class_series, coach_profile: :user).find_by(id: id.to_s)
        return unless group_class && (readable?(group_class, user) || (had && had?(group_class, user)))

        group_class unless GroupClasses::Hiding.hidden_from?(group_class, user, now: now)
      end

      def self.readable?(group_class, user)
        places = GroupClassPlace.where(group_class: group_class, id: Family.places(user).select(:id))
        places.where(status: %w[confirmed paying giving]).or(places.late).exists? ||
          GroupClasses::Hiding.members(group_class).exists?(id: Family.members(user).select(:id)) ||
          GroupClasses::WaitingList.waits(group_class).exists?(id: Family.waits(user).select(:id))
      end

      def self.had?(group_class, user)
        Family.places(user).exists?(group_class: group_class) || GroupClassWait.where(group_class: group_class).exists?(id: Family.waits(user).select(:id))
      end
      private_class_method :had?

      def initialize(group_class, user, now:)
        @class = group_class
        @now = now
        @user = user
        @series = group_class.group_class_series
        @week = !@series.nil? && group_class != @series.class_to_show(now)
        @page = GroupClasses::Page.new(group_class, user, now: now, one_week: @week)
      end

      def call
        coach = @page.coach
        { id: @class.id, state: @page.state.to_s, weekly: @class.weekly?, title: @page.title, when: Copy.past_day_time(@class.starts_at, @now),
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          lines: [ class_line, @page.intro, @page.own_line, @page.weather_line, *@page.no_show_lines, *@page.given_lines, *@page.late_lines, *@page.taken_early_lines, @page.money_back_line ].compact,
          waits: @page.my_wait_rows.map { wait_row(_1) },
          approvals: approvals, description: (@page.description if details?), rows: rows, notes: notes, learners: learners,
          buttons: { join: (@page.join_button if @page.join_form?), wait: wait_button,
                     message: (@page.message_label if @page.chat_path && coach.user_id != @user.id),
                     coach_page: (@page.coach_page_label if @page.coach_page_path && coach.user_id != @user.id),
                     booking_page: (@page.booking_page_button if @page.state == :taken) },
          invite: invite,
          report_weather: no_shows([ @page.weather_button ].compact, "weather").first,
          report_no_show: no_shows(@page.no_show_buttons, "no_show"), take_back_no_show: no_shows(@page.no_show_take_backs, "no_show/take_back"),
          disagreements: @page.disagreements.map { disagreement(_1) }, report_disagreement: @page.disagree_buttons.map { disagree_button(_1, _1.label) },
          join: (join_step if @page.join_form?), wait: (wait_step if wait_button),
          web_url: web_url, chat_url: WebAddress.url("chat/#{coach.slug}") }
      end

      private

      def details? = @page.details?

      # Which class it is, where neither the title nor the sentences under it say ("This class is full").
      def class_line = ("#{@class.shown_title} with #{@page.coach_name}." if @page.attended? || %i[open joined].exclude?(@page.state))

      # A payment for a place the bank wants approved, one that isn't paid, or a place that is lost without a card:
      # hicoach.app's page for it, which the app opens as its own screen (piece A5).
      def approvals
        @page.payments_waiting.map { { line: _1.line, button: _1.button, web_url: WebAddress.url(_1.path.delete_prefix("/")) } }
      end

      def rows
        return [] unless details?

        @page.rows.map { |label, value| { label: label, value: value, maps_url: (Places.maps_url(@class) if label == "Place") } }
      end

      # The page's two boxes under the rows, until the class starts.
      def notes
        return [] unless details? && !@page.started?

        prices = [ *@page.price_lines, @page.change_line, @page.distance_line, @page.price_note, @page.minimum_line, @page.cancel_line, @page.weather_rule_line ].compact
        [ { label: "What each student pays", lines: prices },
          ({ label: "Before you join", lines: [ @page.prerequisite ] } if @page.prerequisite) ].compact
      end

      # Each of the family's learners with a place to cancel, with the pop-up's words.
      def learners
        return [] unless @page.state == :joined

        @page.my_learners.reject(&:monthly).map do |learner|
          { id: learner.id, name: learner.name, button: learner.button, question: learner.question, note: learner.note, cost: learner.cost,
            choices: learner.choices.map { |scope, label| { scope: scope, label: label, shown_cost: learner.shown_cost[scope] } }, keep: @page.keep_button(learner),
            line: @page.leave_line(learner) }
        end
      end

      # For each of the family's places (report_weather: the one it is sent for), from 10 minutes into the class: reporting that the coach didn't show up, and
      # taking the report back while it waits. learner_id is sent with either.
      def no_shows(buttons, path)
        buttons.map { { learner_id: _1.learner_id, label: _1.label, api_path: "#{api_path}/#{path}" } }
      end

      # What was written about one of the family's places, as a lesson's screen has it (LessonScreen), with the button to
      # send this side or to add files; and reporting one nobody has written about.
      def disagreement(disagreed)
        page = disagreed.page
        DisagreementScreen.box(page, page.subject).merge(
          report: (disagree_button(disagreed, disagreed.label) if page.writable?),
          add_files_button: (disagree_button(disagreed, Disagreements::Page::FILES_LABEL) if !page.writable? && page.files_form)
        )
      end

      def disagree_button(disagreed, label)
        place = disagreed.page.subject
        { place_id: place.id, label: label, api_path: DisagreementScreen.api_path(place) }
      end

      # The join form: who, the lines under it (what is held on the card, and when), and its button. one_week: the
      # learners the lines say this week only for, and one_week_class that week's class: the app sends both back, and shown and shown_card.
      def join_step
        { api_path: "#{api_path}/join", who: who("Who is joining?", @page.myself_ticked?, GroupClasses::Join),
          one_week: @page.one_week_ids, one_week_class: @page.group_class.id, shown: @page.shown_to_join, shown_card: @page.shown_card, lines: [ @page.weekly_line, @page.payment_line, *paying_with ].compact, ways: nil, button: @page.join_button,
          blocked: blocked(@page.card_button) }
      end

      # Someone in line: where they stand, leaving, and changing to the other way (sent to wait_way as way, with shown).
      def wait_row(row)
        { learner_id: row.learner_id, line: row.line, button: row.button,
          other_way: { way: row.other_way, button: row.other_button, api_path: "#{api_path}/wait_way", shown: @page.shown } }
      end

      # The waiting list's form, with what joining it means first, and the two ways to pick from (sent as way).
      def wait_step
        { api_path: "#{api_path}/wait", who: who("Who is joining the waiting list?", @page.myself_waits?, GroupClasses::JoinWaitingList), lines: [ *@page.wait_lines, *paying_with ],
          ways: { label: GroupClasses::Page::WAY_QUESTION,
                  options: @page.wait_ways.map { |way, label, line| { way: way, label: label, line: line } } },
          one_week: [], one_week_class: @class.id, # the app reads both steps alike; only joining has the first
          shown: @page.shown, shown_card: @page.shown_card,
          button: GroupClasses::Page::WAIT_BUTTON, blocked: (blocked(nil) if @page.owes?) }
      end

      # By id for the family's own class; someone who only has the link sends its code.
      def api_path = "/api/v1/student/group_classes/#{self.class.readable?(@class, @user) ? @class.id : @class.shared_code}"

      # "Bring a friend", for a student with a place while a friend could still join. share is what the app's share
      # sheet takes, as a coach's link has it.
      def invite
        return unless (invite = @page.invite)

        { title: GroupClasses::Page::INVITE_TITLE, line: invite.line, button: GroupClasses::Page::INVITE_BUTTON,
          share: { url: invite.url, shown: invite.shown, code: @class.shared_code, heading: invite.heading, message: invite.message } }
      end

      # The login itself (ticked to start with unless it is in already), each child it has, and a new child by name and
      # birth year; each child named takes a place. Sent as myself, child_names and child_birth_years. `in` says who
      # has a place already, by the rule of the service the form is sent to (Join or JoinWaitingList), so the app doesn't
      # send them again.
      def who(label, myself, service)
        { label: label, myself: { label: "Me, #{@user.name}", ticked: myself, in: @page.myself_in?(service) },
          children: @page.children(service),
          new_child: { button: GroupClasses::Page::CHILD_BUTTON, name_label: "A child's name", birth_year_label: "That child's birth year",
                       birth_year_hint: "Needed for a child you haven't added before.", years: @page.birth_years,
                       max_length: GroupClasses::Join::NAME_MAX },
          most_children: @page.child_fields }
      end

      # "Paying with Visa ending 4242.": the card is changed under Account.
      def paying_with = @page.paying_with&.then { "#{_1}." }

      # What stops this login joining for now, with the hicoach.app page that fixes it; nil when nothing does.
      def blocked(card_button)
        card_url = WebAddress.url(@page.card_page.delete_prefix("/"))
        if @page.owes? then { line: GroupClasses::Page::OWES_LINE, button: CardPage::OWED_BUTTON, web_url: card_url }
        elsif @page.card_missing? then { line: @page.card_line, button: card_button, web_url: card_url }
        end
      end

      def wait_button
        return unless @page.wait_form?

        @page.state == :full ? GroupClasses::Page::WAIT_BUTTON : GroupClasses::Page::WAIT_OTHERS_BUTTON
      end

      # hicoach.app shows a later week of a weekly class only to someone with a place in it (?week=).
      def web_url
        return @class.url unless @week && @class.status == "open" && Family.places(@user).confirmed.exists?(group_class: @class)

        WebAddress.url(GroupClasses::Page.week_path(@class).delete_prefix("/"))
      end
    end
  end
end
