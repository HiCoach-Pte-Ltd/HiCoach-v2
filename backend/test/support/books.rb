# What the tests of two things at the same moment and of five weeks of jobs share: a stand-in for Airwallex, people
# who book, and the sums that must be right whatever happened. A test that includes it sets @bank, @tennis, @mia and
# @ned (its two coaches).
module Books
  # Airwallex, with cards that behave each in their own way.
  class Bank < Payments::Fake
    # declines, asks_first: the customers whose card is declined, or whose bank wants to approve the payment.
    # turned_away: while set, the coaches' bank turns every transfer away.
    attr_reader :declines, :asks_first
    attr_accessor :turned_away

    def initialize
      super
      @declines = []
      @asks_first = []
    end

    def confirm_hold(intent_id, customer_id:, consent_id:)
      self.decline_with = ("insufficient_funds" if declines.include?(customer_id))
      self.needs_action = asks_first.include?(customer_id)
      super
    end

    # What Airwallex would have done by itself since: transfers and refunds arrive.
    def settle_transfers
      @payouts.each_value { _1.merge!(turned_away ? { state: "FAILED", failure_reason: "account closed" } : { state: "PAID" }) if _1[:state] == "SCHEDULED" }
      @refunds.each_value { _1[:state] = "SETTLED" if _1[:state] == "RECEIVED" }
    end
  end

  # Every error the app reports to its error tracker.
  class Errors
    attr_reader :all

    def initialize = @all = []
    def report(error, handled:, severity:, context:, source: nil) = @all << "#{Time.current.in_time_zone} #{error.class}: #{error.message} #{context.except(:job)}"
  end

  # Every row of every table, for tests outside a transaction. Emptying a table with TRUNCATE takes a second for all
  # of them, so the rows are deleted, with the foreign keys looking away. The next test loads the sample people again.
  def empty_the_database(but: [])
    kept = but.to_h { [ _1, _1.all.map(&:attributes) ] }
    connection = ActiveRecord::Base.connection
    connection.transaction do
      connection.execute("SET LOCAL session_replication_role = replica")
      connection.execute((connection.tables - %w[schema_migrations ar_internal_metadata]).map { "DELETE FROM #{_1};" }.join)
      kept.each { |table, rows| table.insert_all!(rows) }
    end
  end

  # --- the people ----------------------------------------------------------------------------------

  def coach(name, slug)
    user = User.create!(email: "#{slug}@example.sg", name: name, roles: %w[coach])
    CoachProfile.create!(user: user, slug: slug).tap do |made|
      CoachSport.create!(coach_profile: made, sport: @tennis, hourly_rate_cents: 8000)
      (1..7).each { WeeklyAvailability.create!(coach_profile: made, weekday: _1, start_minute: 7 * 60, end_minute: 21 * 60) }
      Coach::SaveBankAccount.new(made, bank: "dbs", account_number: "0012345678", account_name: name, now: Time.current).call
    end
  end

  def student(name, coach: @mia, card: true)
    user = User.create!(email: "#{name.downcase}@example.sg", name: "#{name} Tan", roles: %w[student])
    learner = Learner.create!(name: user.name, user: user)
    CoachStudent.create!(coach_profile: coach, payer: user, learner: learner, joined_on: Date.current)
    give_card(user) if card
    user
  end

  def own(user) = Learner.find_by!(user: user)

  # The coach books it for a student with credit.
  def weekly(user, start, hours: 1, coach: @mia)
    params = { student: { learner_id: own(user).id, payer_id: user.id }, starts_at: t(start).iso8601, duration_minutes: hours * 60, repeats: true,
               place_chosen_by: "coach", location_name: "Kallang Tennis Centre", court_booker: "coach" }
    Lessons::BookConfirmed.new(coach, ActionController::Parameters.new(params), now: Time.current).call
  end

  # The student asks for it on the booking page and the coach accepts.
  def weekly_asked(user, start, hours: 1, coach: @mia)
    series = Requests::Book.new(user, coach, times: [ t(start) ], length: hours * 60, repeat: true, now: Time.current).call.series.sole
    Requests::AcceptSeries.new(coach, series, now: Time.current).call
  end

  def package(hours, price, payout: "per_lesson", weeks: 52)
    Package.create!(coach_profile: @mia, sport: @tennis, hours: hours, price_cents: price, payout: payout, expiry_weeks: weeks)
  end

  def buy(user, package, renew:)
    Packages::Buy.new(PackageLink.create!(coach_profile: @mia, package: package), user, now: Time.current, auto_renew: renew).call
  end

  def ask(user, start) = Requests::Book.new(user, @mia, times: [ t(start) ], now: Time.current).call.lessons.sole
  def accept(user, start) = Requests::AcceptBooking.new(@mia, lesson(user, start), now: Time.current).call
  def lesson(user, start) = Lesson.where(status: %w[confirmed waiting_for_coach completed cancelled]).find_by!(payer: user, starts_at: t(start))
  def cancel(user, start, scope: "this_lesson") = Lessons::CancelByStudent.new(user, lesson(user, start), scope: scope, now: Time.current).call

  def group_class(start, weekly:)
    params = { starts_at: t(start).iso8601, duration_minutes: 60, repeats: weekly, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 2, rates: [ 6000, 5000, 5500 ].each_with_index.map { |cents, i| { students: i + 2, hourly_rate_cents: cents } } }
    GroupClasses::Create.new(@mia, ActionController::Parameters.new(params), now: Time.current).call
  end

  def join(group_class, *users) = users.each { GroupClasses::Join.new(group_class, _1, now: Time.current, myself: true).call }

  def coaches = [ @mia, @ned ]
  def earnings = CoachEarning.where(coach_profile: coaches)
  def lessons = Lesson.where(coach_profile: coaches)
  def places = GroupClassPlace.where(group_class: GroupClass.where(coach_profile: coaches))
  def title(thing) = thing.is_a?(Lesson) ? "#{thing.payer&.name}'s lesson of #{thing.starts_at.in_time_zone.strftime('%-d %b %H:%M')}" : "#{thing.payer.name}'s place on #{thing.group_class.starts_at.in_time_zone.strftime('%-d %b')}"

  # Every cent Airwallex took is a payment HiCoach recorded, and every payment has the coach's one earning.
  def wrong_money
    taken = @bank.captured.sum(&:last)
    recorded = CardPayment.where(status: "charged").sum(:charged_cents) + PackagePurchase.paid.sum(:charged_cents)
    wrong = []
    wrong << "Airwallex took #{taken}, HiCoach recorded #{recorded}" if taken != recorded
    { lesson_id: [ lessons, %w[lesson_charge cancellation_charge] ], group_class_place_id: [ places, %w[class_charge] ] }.each do |key, (things, sources)|
      things.includes(:card_payments, :unpaid_charge).find_each do |thing|
        charged = thing.card_payments.select { _1.status == "charged" }
        earned = CoachEarning.where(key => thing.id, source: sources)
        # HiCoach paid the coach for what is owed, or was paid outside the app: one earning, with no charge or one.
        if thing.unpaid_charge&.then { _1.covered? || _1.paid_to == "hicoach" }
          wrong << "#{title(thing)} has #{earned.size} earnings, though HiCoach covered it or was paid outside" if earned.size != 1
          wrong << "#{title(thing)} was paid outside the app and by card" if thing.unpaid_charge.paid_to && charged.any?
          next
        end
        wrong << "#{title(thing)} was charged #{charged.size} times" if charged.size > 1
        wrong << "#{title(thing)} has #{charged.size} charges and #{earned.size} earnings" if charged.size != earned.size
        next if charged.empty? || earned.empty?

        coachs = thing.fee.coach_receives_cents(charged.first.charged_cents)
        wrong << "#{title(thing)}: S$#{charged.first.charged_cents / 100.0} charged, #{earned.first.amount_cents} earned, not #{coachs}" if earned.first.amount_cents != coachs
      end
    end
    PackagePurchase.paid.where(coach_profile: coaches).find_each do |bought|
      got = bought.coach_earnings.where(source: %w[package_upfront package_credit_used package_credit_expired]).sum(:amount_cents)
      wrong << "#{bought.payer.name}'s package paid the coach #{got} of #{bought.coach_cents}, recorded #{bought.paid_out_cents}" if got != bought.paid_out_cents || got > bought.coach_cents
      wrong << "#{bought.payer.name}'s package is finished and #{bought.coach_cents - got - bought.paid_back_cents} was never paid" if bought.settled? && !bought.upfront? && got + bought.paid_back_cents != bought.coach_cents
    end
    wrong
  end

  # A lesson that went ahead is paid for once: by credit, by card, or owed. One that didn't costs nothing.
  def wrong_lessons(now)
    lessons.where(ends_at: ..now - 1.hour).includes(:cancellation, :unpaid_charge, :credit_uses, :card_payments).flat_map do |lesson|
      credit = lesson.credit_uses.select { _1.status == "used" }.sum(&:minutes)
      card = lesson.card_payments.select { _1.status == "charged" }.sum(&:charged_cents)
      owed = lesson.unpaid_charge && !lesson.unpaid_charge.paid? ? lesson.unpaid_charge.amount_cents : 0
      outside = lesson.unpaid_charge&.paid_to && credit.zero? ? lesson.unpaid_charge.amount_cents : 0
      # Nothing is charged while the account is switched off, and the hold waits (SwitchedOff).
      next [] if card.zero? && lesson.payer && Identity::Access.refused?(lesson.payer)

      free = %w[declined expired].include?(lesson.status) || (lesson.status == "cancelled" && !lesson.cancellation.charged?)
      due = free ? 0 : Lesson.price_cents_for(lesson.rate_cents, lesson.duration_minutes - credit)
      wrong = []
      wrong << "#{title(lesson)} is #{lesson.status}, and it is over" unless %w[completed cancelled declined expired].include?(lesson.status)
      wrong << "#{title(lesson)} (#{lesson.status}, #{credit} min of credit) should cost the card #{due}: #{card} charged, #{owed} owed, #{outside} settled outside" if card + owed + outside != due
      wrong << "#{title(lesson)} was free and used credit" if free && credit.positive?
      wrong
    end
  end

  def wrong_credit
    CreditBatch.where(coach_profile: coaches).includes(:credit_uses, :payer).flat_map do |batch|
      raw = batch.minutes - batch.taken_minutes
      wrong = []
      wrong << "#{batch.payer.name}'s #{batch.source} credit: #{-raw} minutes more were used than given" if raw.negative?
      batch.credit_uses.each do |use|
        ended = %w[completed cancelled declined expired].include?(use.lesson.status)
        wrong << "#{title(use.lesson)} is over and still reserves credit" if use.reserved? && ended
      end
      wrong
    end + lessons.where(status: "confirmed").select { |l| l.reserved_credit_minutes != l.credit_uses.reject(&:returned?).sum(&:minutes) }
                 .map { "#{title(_1)} says it reserves #{_1.reserved_credit_minutes} minutes and its credit says otherwise" }
  end

  def wrong_wallets(now)
    coaches.flat_map do |coach|
      wallet = Coach::Wallet.new(coach, now: now).call
      earned = earnings.where(coach_profile: coach).sum(:amount_cents)
      asked = coach.withdrawals.sum(:amount_cents)
      paid = coach.withdrawals.where(status: "paid").sum(:amount_cents)
      sent = Payout.where(withdrawal: coach.withdrawals, status: "paid").sum(:amount_cents)
      wrong = []
      wrong << "#{coach.user.name}: #{wallet[:available_cents]} available + #{wallet[:pending_cents]} pending + #{asked} withdrawn is not the #{earned} earned" if wallet[:available_cents] + wallet[:pending_cents] + asked != earned
      wrong << "#{coach.user.name}: #{paid} said to be paid, #{sent} sent" if paid != sent
      wrong + coach.withdrawals.select { _1.payouts.count { |p| p.status != "failed" } > 1 }.map { "#{coach.user.name}: a withdrawal was sent twice" }
    end + (back = @bank.refunds.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
           back == CardRefund.where(status: %w[sent done]).sum(:amount_cents) ? [] : [ "Airwallex sent #{back} back to cards, and HiCoach recorded something else" ]) +
      (at_bank = @bank.payouts.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
           ours = Payout.where.not(status: %w[failed starting]).sum(:amount_cents)
           at_bank == ours ? [] : [ "Airwallex sent #{at_bank}, HiCoach recorded #{ours}" ])
  end

  # The same words, about the same thing, twice.
  def wrong_notices
    # A package bought again, or a payout of the same amount, has the same words: one notice for each.
    bought = PackagePurchase.paid.where(coach_profile: coaches)
    wrong = { "package_bought" => bought.count, "package_renewed" => bought.where.not(renewed_from_id: nil).count,
              "payout_paid" => Payout.where(status: "paid").count }
            .reject { |kind, times| Notification.where(kind: kind).count == times }.map { |kind, times| "#{kind} was told #{Notification.where(kind: kind).count} times, not #{times}" }
    # Credit a dispute takes is told each time: an hour now, and the same again when a lesson gives an hour up.
    wrong + Notification.where.not(kind: %w[package_bought package_renewed payout_paid package_charge_disputed]).group(:user_id, :kind, :lesson_id, :recurring_series_id, :data).having("COUNT(*) > 1").count.map do |(user, kind, lesson, _, data), times|
      "#{User.find(user).name} was told #{kind} #{times} times#{" about #{title(Lesson.find(lesson))}" if lesson}: #{data}"
    end
  end

  def stuck(now)
    wrong = lessons.where(status: %w[waiting_for_coach waiting_for_student], starts_at: ..now).map { "#{title(_1)} still waits for an answer" }
    CardPayment.open.includes(:lesson, group_class_place: :group_class).each do |payment|
      over = payment.occasion.ends_at < now - 1.hour || %w[cancelled declined expired].include?(payment.occasion.status)
      over = false if Identity::Access.refused?(payment.payer)
      # A place in a class still owed for: it waits for the student to approve it with their bank, or to pay again.
      over = false if payment.group_class_place && UnpaidCharge.owing.exists?(group_class_place: payment.group_class_place)
      wrong << "#{title(payment.lesson || payment.group_class_place)} is over and S$#{payment.amount_cents / 100} is still #{payment.status}" if over
    end
    ours = CardPayment.where(status: "held").pluck(:intent_id)
    @bank.held.each { |id, cents| wrong << "Airwallex holds #{cents} on a card and HiCoach doesn't know (#{id})" unless ours.include?(id) }
    wrong + PackagePurchase.where(status: "starting", created_at: ..now - 2.days).map { "#{_1.payer.name}'s package never finished" } +
      PackagePurchase.paid.where(coach_profile: coaches, settled_at: nil).joins(:credit_batch).where(credit_batches: { expires_on: ...now.to_date - 1 })
                     .map { "#{_1.payer.name}'s credit ran out and the coach wasn't paid the rest" } +
      CardRefund.where(status: %w[starting failed], created_at: ..now - 1.day).map { "a refund of #{_1.amount_cents} is #{_1.status}" } +
      GroupClass.where(coach_profile: coaches, status: "open", settled_at: nil, ends_at: ..now - 1.hour).map { "the class of #{_1.starts_at.in_time_zone} was never settled" }
  end
end
