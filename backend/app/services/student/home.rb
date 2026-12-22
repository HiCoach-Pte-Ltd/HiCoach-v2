module Student
  # What the student's home (hicoach.app/home) shows (spec, "Student side, 8 Dec 2026"): the next
  # lesson, what waits for them, what waits for their coach, the lessons and group classes of the
  # next 4 weeks, and their coaches (Agenda). The view shows every sentence as given. The cards are the
  # app's (App::Cards), each with the page it opens here, so a lesson is worded the same on Home, on the
  # Lessons tab and in the app (spec, small choice 2 of 21 Dec 2026).
  class Home
    # Someone with nothing booked, nothing waiting and no coach yet; and a home with nothing booked soon.
    NEW_TITLE = "No lessons yet".freeze
    NEW_LINE = "Open the link your coach sent you, or ask them for their HiCoach booking page.".freeze
    # The app's Home for someone with no coach at all (HasCoach; slice 11, gap choice 3), with the button to
    # Find a coach (Recommended: Claude's choice, 14 Dec 2026).
    FIND_LINE = "Find a coach, or open your coach's link.".freeze

    # Whether Home offers "Find a coach": only to someone who has no coach yet (HasCoach).
    def self.find_coach?(user) = !HasCoach.call(user)

    # A weekly class's week opens a page of its own for someone who doesn't come every week.
    def self.class_path(group_class, every_week)
      group_class.weekly? && !every_week ? GroupClasses::Page.week_path(group_class) : "/g/#{group_class.shared_code}"
    end
    # One of the student's coaches: where to book and to message them, and the credit the student
    # has with them ("3 h of credit until 1 Oct"; Agenda#credit_lines).
    # closed_line: said in place of "Book" and "Message" for a coach who can't be booked now.
    # review: "Rate Daniel" or "Change your review" (ReviewPage.link), once a lesson has been taught; or nil.
    CoachCard = Data.define(:name, :first_name, :photo_url, :booking_path, :chat_path, :credit_lines, :renewals, :closed_line, :review)
    # A package of theirs and whether it renews by itself: the button turns that off or on (a form
    # posted to path), or, with no saved card, takes them to add one (a link). id: the purchase's; renews: whether it
    # renews by itself now. now_cents: what turning it on takes from the card at once, because that buys the next
    # package (Packages::Renew#price_now_cents); else nil.
    Renewal = Data.define(:id, :renews, :line, :button, :path, :post, :now_cents) do
      def initialize(now_cents: nil, **rest) = super

      # Said before it is turned on (Recommended: Claude's choice, 16 Dec 2026).
      def now_line = ("Turning this on buys the next package now: #{Copy.money(now_cents)} from your card." if now_cents)
      # "Turn on and pay S$955" when it is paid now.
      def button_line = now_cents ? "#{button} and pay #{Copy.money(now_cents)}" : button
    end

    def initialize(user, now:)
      @user = user
      @now = now
      @agenda = Agenda.new(user, now: now)
    end

    def first_name = Copy.first_name(@user.name)

    # "Sat 12 Dec", beside the greeting.
    def today = Copy.day(@now)

    # "S$80 to pay", with the way to "Your card" (CardPage.on_home); or nil.
    def to_pay
      return @to_pay if defined?(@to_pay)

      @to_pay = CardPage.on_home(@user, now: @now)
    end

    # The payments their bank wants to approve with them, each with its line and the page where they do it. A lesson
    # or a place not approved in time is lost, so Home says it (Payments::Approval, ClassApproval).
    def to_approve
      @to_approve ||= Payments.on? ? [ Payments::Approval, Payments::ClassApproval ].flat_map { _1.waiting(@user, now: @now) } : []
    end

    def to_approve_title = "#{to_approve.size} #{'payment'.pluralize(to_approve.size)} to approve"

    # A card that has expired with lessons still to be held on it (CardPage.expired_on_home); or nil.
    def expired_card = @expired_card ||= CardPage.expired_on_home(@user, now: @now)

    def nothing_soon_line = "Nothing booked in the next #{Agenda::WEEKS_AHEAD} weeks."

    # The next confirmed lesson or class that hasn't ended, or nil.
    def next_lesson = @agenda.next_up&.then { cards.booked(_1) }

    # The confirmed lessons and group classes after the next one, up to 4 weeks from now. One that somebody asked
    # to move is under what waits, and not here again.
    def later_lessons = (@agenda.upcoming - [ @agenda.next_up ]).reject { @agenda.moving?(_1) }.map { cards.booked(_1) }

    # The coach's disagreements about a lesson, lesson links to confirm and the coach's reschedule
    # requests to answer.
    def waiting_for_you
      @waiting_for_you ||= @agenda.disagreements.map { cards.disagreement(_1) } + @agenda.open_links.map { cards.link(_1) } +
                           @agenda.coach_moves.map { cards.coach_move(_1) }
    end

    # The student's own requests the coach hasn't answered: bookings, weekly lessons, new times.
    def waiting_for_coach
      @waiting_for_coach ||= @agenda.requests.map { cards.request(_1) } + @agenda.own_moves.map { cards.own_move(_1) }
    end

    # The skipped weeks of the weekly lessons that another time can be picked for (SkippedWeeks),
    # earliest first.
    def skipped_weeks = @skipped_weeks ||= @agenda.skipped_weeks.map { cards.skipped_week(_1) }

    def coaches
      @coaches ||= @agenda.coaches.map do |coach|
        name = coach.user.name
        CoachCard.new(name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
                      booking_path: "/#{coach.slug}", chat_path: "/chat/#{coach.slug}", credit_lines: @agenda.credit_lines(coach),
                      renewals: renewals(coach), closed_line: (Copy.refusal("coach_off") unless Identity::Access.bookable?(coach)),
                      # shortcut: three small queries a coach card; batch them if a family ever has many coaches.
                      review: ReviewPage.link(@user, coach, now: @now))
      end
    end

    # The waiting lists of full classes they are on, for classes still to come, soonest first.
    def waiting_lists
      @waiting_lists ||= @agenda.waits.map { cards.wait(_1) }
    end

    # Nothing booked, nothing waiting and no coach yet.
    def empty?
      waiting_lists.empty? && @agenda.upcoming.empty? && waiting_for_you.empty? && waiting_for_coach.empty? && skipped_weeks.empty? && coaches.empty?
    end

    # Their packages with this coach that can still renew (Packages::Renew), with the switch for it.
    # One that has been renewed shows as its renewal. Packages bought before auto-renew was built start
    # off, and the student can turn them on here (Joshua, 11 Dec 2026), but not while the coach's account is shut.
    def renewals(coach)
      PackagePurchase.paid.where(payer_id: @user.id, coach_profile_id: coach.id, renewed_at: nil)
                     .includes(:sport, :package, :credit_batch).order(:paid_at)
                     .select { Packages::Renew.switchable?(_1, now: @now) && (_1.auto_renew || Identity::Access.bookable?(coach)) }
                     .group_by { Copy.package_title(_1.hours, _1.sport.name) }.flat_map do |title, purchases|
        # Two of the same package are told apart by when each was bought.
        purchases.map { renewal(_1, purchases.size > 1 ? "#{title} bought #{Copy.day_time(_1.paid_at)}" : title) }
      end
    end

    private

    # The app's cards, each with the page it opens on hicoach.app.
    def cards = @cards ||= App::Cards.new(@user, now: @now, web: true)

    def renewal(purchase, title)
      path = "/account/packages/#{purchase.id}/auto_renew"
      if purchase.auto_renew
        Renewal.new(id: purchase.id, renews: true, line: "Your #{title} renews automatically.", button: "Turn off", path: "#{path}_off", post: true)
      elsif @user.usable_card(Credits.today(@now))
        # shortcut: one more read for each package that is off; a login has a handful at most.
        Renewal.new(id: purchase.id, renews: false, line: "Your #{title} doesn't renew automatically.", button: "Turn on", path: "#{path}_on", post: true,
                    now_cents: Packages::Renew.new(purchase, now: @now).price_now_cents)
      else
        Renewal.new(id: purchase.id, renews: false, line: "Your #{title} doesn't renew automatically.", button: "Add a card to turn it on",
                    path: "/account/card", post: false)
      end
    end
  end
end
