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
    # Said to everyone with no coach for some weeks after the move from the old app: somebody whose account didn't move,
    # or who signed in with another email, gets a new, empty one. It is the same for every email, so it tells nobody
    # who the old app knew. It ends by itself.
    OLD_APP_LINE = "Used HiCoach before? If your lessons aren't here, sign in with the email you used then, or write to #{Emails::HELP}.".freeze
    OLD_APP_SHOWN = 8.weeks

    def self.find_line(now: Time.current) = [ FIND_LINE, (OLD_APP_LINE if just_moved?(now)) ].compact.join(" ")

    # Before signing in, in the words of the app's sign-in screen.
    OLD_APP_SIGN_IN_LINE = "Had the old HiCoach app? Sign in the same way as before.".freeze

    def self.just_moved?(now = Time.current)
      moved_at = V1Import.pick(:created_at)
      moved_at.present? && now < moved_at + OLD_APP_SHOWN
    end

    # The same for someone whose coaches are all gone (Recommended: Claude's choice, 23 Dec 2026). Never why.
    GONE_LINE = "Find a coach, or open another coach's link.".freeze

    # On hicoach.app's empty tabs, to a coach with no coach of their own, who would read that their lessons are gone: where
    # they are (Recommended: Claude's choice, 24 Dec 2026). In the app a coach opens on their own side.
    COACH_TITLE = "Your coaching is in the coach app".freeze
    COACH_LINE = "Your lessons, students and wallet are in the HiCoach app on your phone, and in a browser. This page is for lessons you take yourself.".freeze
    COACH_BUTTON = "Open the coach app".freeze

    # What Home says with its "Find a coach" button: only to someone who has no coach (HasCoach); else nil.
    def self.find_coach(user, now: Time.current)
      return if HasCoach.call(user)

      gone = HasCoach.gone(user)
      return { title: NEW_TITLE, line: find_line(now: now), button: Explore::Words::TITLE } if gone.empty?

      who = gone.one? ? "#{Copy.first_name(gone.first.user.name)} is" : "Your coaches are"
      { title: "#{who} no longer on HiCoach", line: GONE_LINE, button: Explore::Words::TITLE }
    end

    # A weekly class's card opens its own week, as in the app: the class's own link always shows the next one.
    def self.class_path(group_class)
      group_class.weekly? ? GroupClasses::Page.week_path(group_class) : "/g/#{group_class.shared_code}"
    end
    # One of the student's coaches: where to book and to message them, and the credit the student
    # has with them ("3 h of credit until 1 Oct"; Agenda#coach_credit_lines).
    # closed_line: said in place of "Book" and "Message" for a coach who can't be booked now.
    # not_renewed: the packages of theirs that didn't renew lately (NotRenewed).
    # review: "Rate Daniel" or "Change your review" (ReviewPage.link), once a lesson has been taught; or nil.
    CoachCard = Data.define(:name, :first_name, :photo_url, :booking_path, :chat_path, :credit_lines, :renewals, :not_renewed, :closed_line, :review)
    # A package of theirs and whether it renews by itself: the button turns that off or on (a form
    # posted to path), or, with no saved card, takes them to add one (a link). id: the purchase's; renews: whether it
    # renews by itself now. now_cents: what turning it on takes from the card at once, because that buys the next
    # package (Packages::Renew#price_now_cents); else nil. now_line says it before it is turned on (Recommended: Claude's
    # choice, 16 Dec 2026).
    Renewal = Data.define(:id, :renews, :line, :button, :path, :post, :now_cents, :now_line, :shown) do
      def initialize(now_cents: nil, now_line: nil, shown: nil, **rest) = super

      # "Turn on and pay S$955" when it is paid now.
      def button_line = now_cents ? "#{button} and pay #{Copy.money(now_cents)}" : button
    end

    # A package that didn't renew, or whose payment by hand was let go (Packages::Buy.sweep): why, in the words of the
    # notice the app has, and the page where it is bought again, with that page's button; no button when there is
    # nothing to buy.
    NotRenewed = Data.define(:line, :button, :path)
    # The app and its notices aren't on the website, so Home says it for this long, or until the package is bought again.
    NOT_RENEWED_SHOWN = 4.weeks
    NOT_RENEWED_KINDS = { "package_renewal_stopped" => "See the package", "package_renewal_declined" => "Buy it again",
                          "package_renewal_needs_approval" => "Approve the payment", Packages::Buy::LET_GO_KIND => "Buy it again",
                          Packages::Renew::WAITING_KIND => nil }.freeze
    # Also this one, when it says that a package that was to renew stopped, as staff have renewals off (Packages::Renew#stays_off).
    STOPPED_KIND = "package_renews_soon".freeze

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
    # or a place not approved in time is lost, so Home says it (Payments::Approval, ClassApproval). First the lessons
    # whose hold was lost close to them, which the coach can call off (LostHold). None while staff have stopped the
    # cards (Paused): the lesson's own page says it then.
    def to_approve
      @to_approve ||= if Payments.on? && !Paused.stops_paying?(@user)
        lost = Payments::Approval.to_fix(@user, now: @now)
        waiting = [ Payments::Approval, Payments::ClassApproval ].flat_map { _1.waiting(@user, now: @now) }
        lost + waiting.reject(&:hold_lost?)
      else []
      end
    end

    # "2 payments to approve", "1 payment to fix"; "2 payments need you" with some of each.
    def to_approve_title
      what = case to_approve.map(&:hold_lost?).uniq
      when [ true ] then "to fix"
      when [ false ] then "to approve"
      else "need you"
      end
      "#{to_approve.size} #{'payment'.pluralize(to_approve.size)} #{what}"
    end

    # The button under a line of to_approve, as the lesson's own page has it.
    def approve_label(approval) = approval.hold_lost? ? LessonPage::FIX_LABEL : LessonPage::APPROVE_LABEL

    # A card that has expired with lessons still to be held on it (CardPage.expired_on_home), or no card at all where a
    # moved lesson needs one (missing_on_home); or nil. The app shows either as sent, under this name.
    def expired_card = @expired_card ||= CardPage.expired_on_home(@user, now: @now) || CardPage.missing_on_home(@user, now: @now)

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

    # Lessons sent to the child's other parent, under who they wait for: { "Waiting for Lisa" => cards }.
    def waiting_for_parent
      @waiting_for_parent ||= @agenda.other_parents_links.map { cards.other_parents_link(_1) }.group_by { _1[:status] }
    end

    # The student's own requests the coach hasn't answered: bookings, weekly lessons, new times.
    def waiting_for_coach
      @waiting_for_coach ||= @agenda.requests.map { cards.request(_1) } + @agenda.own_moves.map { cards.own_move(_1) }
    end

    # What they asked for that wasn't booked lately, and how long it stays (Agenda#not_booked). The app says it in a
    # notice, which the website doesn't have.
    NOT_BOOKED_LINE = "Shown here for #{Agenda::NOT_BOOKED_SHOWN.inspect}, or until you next book with the same coach.".freeze
    def not_booked = @not_booked ||= @agenda.not_booked.map { |notice, record| cards.not_booked(notice, record) }

    # The skipped weeks of the weekly lessons that another time can be picked for (SkippedWeeks),
    # earliest first.
    def skipped_weeks = @skipped_weeks ||= @agenda.skipped_weeks.map { cards.skipped_week(_1) }

    def coaches
      @coaches ||= begin
        found = (@agenda.coaches | coaches_not_bought_from).sort_by { _1.user.name }
        reviews = ReviewPage.links(@user, found, now: @now)
        found.map do |coach|
          name = coach.user.name
          CoachCard.new(name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link,
                        booking_path: "/#{coach.slug}", chat_path: "/chat/#{coach.slug}", credit_lines: @agenda.coach_credit_lines(coach),
                        renewals: renewals(coach), not_renewed: not_renewed(coach), closed_line: (Copy.refusal("coach_off") unless Identity::Access.bookable?(coach)),
                        review: reviews[coach.id])
        end
      end
    end

    # The waiting lists of full classes they are on, for classes still to come, soonest first.
    def waiting_lists
      @waiting_lists ||= @agenda.waits.map { cards.wait(_1) }
    end

    # Nothing booked, nothing waiting and no coach yet.
    def empty?
      waiting_lists.empty? && @agenda.upcoming.empty? && waiting_for_you.empty? && waiting_for_parent.empty? && waiting_for_coach.empty? &&
        not_booked.empty? && skipped_weeks.empty? && coaches.empty?
    end

    # Their packages with this coach that can still renew (Packages::Renew), with the switch for it.
    # One that has been renewed shows as its renewal. Packages bought before auto-renew was built start
    # off, and the student can turn them on here (Joshua, 11 Dec 2026), but not while the coach's account or HiCoach is shut.
    def renewals(coach)
      load_renewals
      can_renew(coach).group_by { Copy.package_title(_1.hours, _1.sport.name) }.flat_map do |title, purchases|
        # Two of the same package are told apart by when each was bought.
        purchases.map { renewal(_1, purchases.size > 1 ? "#{title} bought #{Copy.day_time(_1.paid_at)}" : title) }
      end
    end

    # Whether there are any, without working out what each would take from the card.
    def renewals?(coach) = can_renew(coach).any?

    # Their packages with this coach whose renewal didn't go through in the last 4 weeks, unless the same package was
    # bought again since (Recommended: Claude's choice, 22 Dec 2026).
    def not_renewed(coach)
      not_renewed_notices.select { |_, purchase| purchase.coach_profile_id == coach.id }.map do |notice, purchase|
        next renewals_off(purchase) if notice.kind == STOPPED_KIND

        link = links_to_buy_again[link_code(notice)]
        link = nil if link && link.package_id != purchase.package_id
        open = link && PackageLinks::Page.open?(link)
        button, path = NOT_RENEWED_KINDS.fetch(notice.kind), "/p/#{link.display_code}" if open
        # The package's page takes nothing while something is owed (to_pay), and the line says so.
        button, path = to_pay[:button], "/#{CardPage::WEB_PATH}" if button && to_pay
        NotRenewed.new(line: Push::Words.new(notice).message(as_sent: false).body, button: button, path: path)
      end
    end

    # The same sentence for the app's "Your packages", for each of their packages with this coach that was to renew and
    # stopped, as staff have renewals off.
    def stopped_lines(coach)
      not_renewed_notices.filter_map { |notice, purchase| renewals_off(purchase).line if notice.kind == STOPPED_KIND && purchase.coach_profile_id == coach.id }
    end

    private

    # As its notice says it, without the credit left, which the card says as it is now.
    def renewals_off(purchase)
      coach = purchase.coach_profile
      line = "Your #{Copy.package_title(purchase.hours, purchase.sport.name)} doesn't renew automatically."
      return NotRenewed.new(line: line, button: nil, path: nil) unless PackageLinks::Offered.new(coach, @user, now: @now).sells?(purchase.package)
      return NotRenewed.new(line: "#{line} #{CardPage.owed_before_buying(@user)}", button: to_pay[:button], path: "/#{CardPage::WEB_PATH}") if to_pay

      NotRenewed.new(line: "#{line} You can buy it again in #{Copy.first_name(coach.user.name)}'s packages.", button: "See #{Copy.first_name(coach.user.name)}'s packages", path: "/#{coach.slug}/packages")
    end

    def can_renew(coach)
      purchases = still_to_renew.fetch(coach.id, [])
      Identity::Access.bookable?(coach) && !buying_stopped? ? purchases : purchases.select(&:auto_renew)
    end

    # Asked once for all their coaches.
    def buying_stopped?
      return @buying_stopped if defined?(@buying_stopped)

      @buying_stopped = Paused.stops_buying?(@user)
    end

    # { coach id => the packages that can still renew }, read once for every coach: Home has a card for each.
    def still_to_renew
      @still_to_renew ||= PackagePurchase.packages.paid.where(payer_id: @user.id, renewed_at: nil).includes(:package, :credit_batch, :card_disputes).order(:paid_at)
                                         .select { Packages::Renew.switchable?(_1, now: @now) }.group_by(&:coach_profile_id)
    end

    # What the packages' lines, and Packages::Renew for each, read besides: for all of them at once.
    def load_renewals
      @load_renewals ||= ActiveRecord::Associations::Preloader.new(
        records: still_to_renew.values.flatten,
        associations: [ :sport, :payer, { coach_profile: :user, credit_batch: :credit_uses } ]
      ).call
    end

    # [the notice, the purchase that didn't renew], the oldest first.
    def not_renewed_notices
      @not_renewed_notices ||= begin
        notices = Notification.where(user_id: @user.id, kind: [ *NOT_RENEWED_KINDS.keys, STOPPED_KIND ], created_at: (@now - NOT_RENEWED_SHOWN)..).order(:created_at).includes(:user)
                              .select { _1.kind != STOPPED_KIND || (_1.data["stopped"] && !RenewalSwitch.on?) }
        bought = PackagePurchase.where(status: %w[paid failed], payer_id: @user.id, id: notices.map { _1.data["purchase_id"] })
                                .includes(:package, coach_profile: :user).index_by(&:id)
        found = notices.filter_map { |notice| (purchase = bought[notice.data["purchase_id"]]) && [ notice, purchase ] }
        last_paid = PackagePurchase.paid.where(payer_id: @user.id, package_id: found.map { _2.package_id }.uniq).group(:package_id).maximum(:paid_at)
        found.reject do |notice, purchase|
          next !Packages::Renew.waiting_long?(purchase.package, @user, now: @now) if notice.kind == Packages::Renew::WAITING_KIND

          # The package can renew in the very run that let the payment go, whose paid_at is when that run began.
          next credit_since?(purchase, notice) if notice.kind == Packages::Buy::LET_GO_KIND

          last_paid[purchase.package_id]&.>=(notice.created_at)
        end
      end
    end

    def credit_since?(purchase, notice)
      PackagePurchase.paid.where(package_id: purchase.package_id, payer_id: @user.id).joins(:credit_batch)
                     .exists?([ "credit_batches.created_at >= ?", notice.created_at ])
    end

    # The coach of a first package whose payment was let go has no other reason to be on Home, where someone without
    # the app's notices reads of it.
    def coaches_not_bought_from
      not_renewed_notices.filter_map { |notice, purchase| purchase.coach_profile if notice.kind == Packages::Buy::LET_GO_KIND }
                         .uniq.select { Identity::Access.bookable?(_1) }
    end

    # { its code => the link a notice was sent with }, for all of them.
    def links_to_buy_again
      @links_to_buy_again ||= PackageLink.where(code: not_renewed_notices.filter_map { |notice, _| link_code(notice) })
                                         .includes(:package, :package_purchases).index_by(&:code)
    end

    def link_code(notice) = notice.data["link_url"]&.then { PackageLink.normalize(_1.split("/").last) }

    # The app's cards, each with the page it opens on hicoach.app.
    def cards = @cards ||= App::Cards.new(@user, now: @now, web: true)

    def renewal(purchase, title)
      path = "/account/packages/#{purchase.id}/auto_renew"
      if purchase.auto_renew
        Renewal.new(id: purchase.id, renews: true, line: renews_line(purchase, title), button: "Turn off", path: "#{path}_off", post: true)
      elsif @user.usable_card(Credits.today(@now))
        # shortcut: one more read for each package that is off; a login has a handful at most.
        now_cents = Packages::Renew.new(purchase, now: @now).price_now_cents
        if now_cents
          now_line = Packages::AutoRenew.buying_line(purchase, "Turning this on buys the next package now: #{Copy.money(now_cents)} from your card.", now: @now)
          shown = Packages::RenewsAgain.call(purchase.package, @user, now: @now).shown
        end
        Renewal.new(id: purchase.id, renews: false, line: "Your #{title} doesn't renew automatically.", button: "Turn on", path: "#{path}_on", post: true,
                    now_cents: now_cents, now_line: now_line, shown: shown)
      else
        Renewal.new(id: purchase.id, renews: false, line: "Your #{title} doesn't renew automatically.", button: "Add a card to turn it on",
                    path: "/account/card", post: false)
      end
    end

    # "Your 10 hours of tennis renews automatically.", with what else someone without the app's notices has to know:
    # the last time it did, and what is about to be taken from the card or what stops it (Recommended: Claude's
    # choice, 22 Dec 2026).
    def renews_line(purchase, title)
      renew = Packages::Renew.new(purchase, now: @now)
      coach = Copy.first_name(purchase.coach_profile.user.name)
      [ "Your #{title} renews automatically.",
        ("It last renewed on #{Copy.past_day(purchase.paid_at, @now)}#{" for #{Copy.money(purchase.charged_cents)}" if purchase.charged_cents.positive?}." if purchase.renewed_from_id),
        renew.last_hour_line,
        case renew.why_not
        when "price_changed" then "#{coach} has changed it since, so you are asked before anything is bought."
        when "shorter_credit" then "Bought again, its credit would last #{purchase.package.expiry_weeks} weeks, not #{purchase.expiry_weeks}, so you are asked before anything is bought."
        when "no_card" then "It needs a saved card to renew."
        end ].compact.join(" ")
    end
  end
end
