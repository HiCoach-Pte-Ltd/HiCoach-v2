module Student
  module App
    # A group class as the app shows it (spec, "Group classes"): hicoach.app's class page (GroupClasses::Page), every
    # sentence as it writes it, for the class the card opens (for a weekly class, that week). state is the page's:
    # open, joined, waiting, full, started, taken or cancelled. Joining, the waiting list's form, "Bring a friend"
    # and the bank's approval stay on hicoach.app: buttons and approvals carry the website's words, and web_url
    # opens it. Paying monthly is left out (spec: dropped, 11 Dec 2026), and so is a learner who pays monthly.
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
        Family.places(user).exists?(group_class: group_class) || GroupClassWait.for_class(group_class).exists?(id: Family.waits(user).select(:id))
      end
      private_class_method :had?

      def initialize(group_class, user, now:)
        @class = group_class
        @user = user
        @series = group_class.group_class_series
        @week = !@series.nil? && group_class != @series.class_to_show(now)
        @page = GroupClasses::Page.new(group_class, user, now: now, one_week: @week)
      end

      def call
        coach = @page.coach
        { id: @class.id, state: @page.state.to_s, weekly: @class.weekly?, title: @page.title, when: Copy.day_time(@class.starts_at),
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          lines: [ @page.intro, @page.weather_line, *@page.given_lines, *@page.late_lines ].compact,
          waits: @page.my_wait_rows.map { wait(_1) },
          approvals: approvals, description: (@page.description if details?), rows: rows, notes: notes, learners: learners,
          buttons: { join: (@page.join_button if @page.can_join?), wait: wait_button, message: @page.message_label },
          web_url: web_url, chat_url: WebAddress.url("chat/#{coach.slug}") }
      end

      private

      def details? = @page.details?

      # One of the family's places in line (GroupClasses::Page::MyWait): how they wait, the button that
      # changes it (POST waiting_way; null once both ways are told of a place), and a place to take, which
      # hicoach.app does (web_url) until the app has the card.
      def wait(row)
        { learner_id: row.learner_id, line: row.line, button: row.button, way: row.way,
          switch: ({ way: row.switch_way, button: row.switch_button } if row.switch_way),
          take: ({ button: row.take, line: row.take_line, web_url: web_url } if row.take) }
      end

      # A payment for a place the bank wants approved, on hicoach.app's page for it (until the app has the card).
      def approvals
        return [] unless Payments.on?

        @page.places_to_approve.map { { line: _1.line, button: _1.button, web_url: WebAddress.url(_1.path.delete_prefix("/")) } }
      end

      def rows
        return [] unless details?

        @page.rows.reject { _1.first == "Or monthly" }
             .map { |label, value| { label: label, value: value, maps_url: (Places.maps_url(@class) if label == "Place") } }
      end

      # The page's two boxes under the rows.
      def notes
        return [] unless details?

        prices = [ *@page.price_lines, @page.distance_line, @page.price_note, @page.minimum_line, @page.cancel_line ].compact
        [ { label: "What each student pays", lines: prices },
          ({ label: "Before you join", lines: [ @page.prerequisite ] } if @page.prerequisite) ].compact
      end

      # Each of the family's learners with a place to cancel, with the pop-up's words.
      def learners
        return [] unless @page.state == :joined

        @page.my_learners.reject(&:monthly).map do |learner|
          { id: learner.id, name: learner.name, button: learner.button, question: learner.question, note: learner.note, cost: learner.cost,
            choices: learner.choices.map { |scope, label| { scope: scope, label: label } }, keep: @page.keep_button(learner),
            line: @page.leave_line(learner) }
        end
      end

      def wait_button
        return unless @page.can_wait?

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
