require "support/paid_pages"

# What the tests of two things at the same moment and of five weeks of jobs share: a stand-in for Airwallex, people
# who book, and the sums that must be right whatever happened. A test that includes it sets @bank, @tennis, @mia and
# @ned (its two coaches).
module Books
  # Airwallex, with cards that behave each in their own way.
  class Bank < Payments::Fake
    # declines, asks_first: the customers whose card is declined, or whose bank wants to approve the payment.
    # old_card: a card's consent, declined while its owner's other cards aren't.
    # turned_away: while set, the coaches' bank turns every transfer away.
    attr_reader :declines, :asks_first
    attr_accessor :turned_away, :old_card

    def initialize
      super
      @declines = []
      @asks_first = []
    end

    def confirm_hold(intent_id, customer_id:, consent_id:)
      self.decline_with = ("insufficient_funds" if declines.include?(customer_id) || consent_id == old_card)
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

  # Runs a job as soon as it is asked for, and one asked for later when the clock gets there.
  class ClockQueue
    def initialize = @later = []
    def enqueue(job) = ActiveJob::Base.execute(job.serialize)
    def enqueue_at(job, at) = @later << [ at, job.serialize ]
    def enqueue_after_transaction_commit? = false
    def stopping? = false

    def run_due
      due, @later = @later.partition { |at, _| at <= Time.current.to_f }
      due.each { |_, job| ActiveJob::Base.execute(job) }
    end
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
    CoachProfile.create!(user: user, slug: slug, id_checked_at: Time.current).tap do |made|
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

  def book_for(user, start, weekly: false)
    params = { student: { learner_id: own(user).id, payer_id: user.id }, starts_at: t(start).iso8601, duration_minutes: 60, repeats: weekly,
               place_chosen_by: "coach", location_name: "Kallang Tennis Centre", court_booker: "coach" }
    Lessons::BookConfirmed.new(@mia, ActionController::Parameters.new(params), now: Time.current).call
  end

  def package(hours, price, payout: "per_lesson", weeks: 52)
    Package.create!(coach_profile: @mia, sport: @tennis, hours: hours, price_cents: price, payout: payout, expiry_weeks: weeks)
  end

  def buy(user, package, renew:)
    Packages::Buy.new(PackageLink.create!(coach_profile: @mia, package: package), user, now: Time.current, auto_renew: renew, **yes_another(package, user)).call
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
    # Money taken early counts from the moment it is recorded, whatever it pays for in the end. So does what went back
    # because it paid for nothing, and what is only on staff's list.
    known = CardPayment.where(status: %w[charged returned]).or(CardPayment.where.not(taken_early_at: nil))
    recorded = known.sum(:charged_cents) + LeftOverPayment.where.not(card_payment_id: known.select(:id)).sum(:amount_cents) + PackagePurchase.packages.paid.sum(:charged_cents)
    wrong = []
    wrong << "Airwallex took #{taken}, HiCoach recorded #{recorded}" if taken != recorded
    # by hand: made in Airwallex's web app for a bank's enquiry, and recorded by staff.
    by_hand = CardDispute.sum(:refunded_cents)
    moved = taken - by_hand - CardRefund.all.reject(&:failed?).sum(&:amount_cents) - CardDispute.all.select(&:money_taken?).sum(&:amount_cents)
    pages = User.where(id: CardPayment.select(:payer_id)).or(User.where(id: PackagePurchase.select(:payer_id))).sum { PaidPages.moved_cents(_1) }
    wrong << "Airwallex took #{moved} in all, and the Payments pages add up to #{pages}" if moved != pages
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

        coachs = thing.fee.coach_receives_cents(paid_with(charged.first))
        wrong << "#{title(thing)}: S$#{charged.first.charged_cents / 100.0} charged, #{earned.first.amount_cents} earned, not #{coachs}" if earned.first.amount_cents != coachs
      end
    end
    PackagePurchase.paid.where(coach_profile: coaches).find_each do |bought|
      got = bought.coach_earnings.where(source: %w[package_upfront package_credit_used package_credit_expired]).sum(:amount_cents)
      wrong << "#{bought.payer.name}'s package paid the coach #{got} of #{bought.coach_cents}, recorded #{bought.paid_out_cents}" if got != bought.paid_out_cents || got > bought.coach_cents
      wrong << "#{bought.payer.name}'s package is finished and #{bought.coach_cents - got - bought.paid_back_cents} was never paid" if bought.settled? && !bought.upfront? && got + bought.paid_back_cents != bought.coach_cents
    end
    wrong + wrong_left_over + wrong_disputes + wrong_held
  end

  # What a payment paid for: all that was taken, less what nobody earned of it, which goes back to the card or to staff.
  # Of money taken early for a class, what the class didn't cost goes back to the card (M141).
  def paid_with(payment)
    payment.charged_cents - (LeftOverPayment.find_by(card_payment: payment)&.amount_cents || 0) - payment.card_refunds.select(&:over_class_cost?).sum(&:amount_cents)
  end

  # The bank's disputes of a card payment: those of the credit it became are its own too.
  def disputes_of(payment) = CardDispute.where(card_payment: payment).or(CardDispute.where(package_purchase_id: PackagePurchase.where(card_payment: payment).select(:id)))

  # Money that paid for nothing is dealt with once (spec, "Money taken early"). A distance charge goes back to the card by
  # itself (M126), and so does what was taken for a place with nothing to pay (M127), unless the student's bank was asked about
  # the payment: staff then settle it. Never both. The rest is always for staff.
  def wrong_left_over
    LeftOverPayment.includes(:card_refund, card_payment: :payer).flat_map do |left|
      whose = "#{left.card_payment.payer.name}'s S$#{left.amount_cents / 100} left over (#{left.why})"
      by_itself = LeftOverPayment::DISTANCES.include?(left.why)
      wrong = []
      wrong << "#{whose} is more than was taken" if left.amount_cents > left.card_payment.taken_cents
      wrong << "#{whose} was marked settled and goes back to the card too" if left.settled_at && left.card_refund_id
      wrong << "#{whose} goes back as #{left.card_refund.amount_cents}" if left.card_refund && left.card_refund.amount_cents != left.amount_cents
      wrong << "#{whose} doesn't go back to the card, and no bank was asked" if by_itself && left.card_refund_id.nil? && disputes_of(left.card_payment).none?
      wrong << "#{whose} is for staff, and goes back by itself" if left.card_refund_id && !by_itself && !left.goes_back_by_itself?
      wrong
    end + CardPayment.where.not(taken_early_at: nil).where("surcharge_cents > 0").where(status: %w[charged credited]).includes(:lesson, :left_over_payment).filter_map do |payment|
      # The distance charge in it is owed only for a trip that was made, or is charged though none was.
      lesson = payment.lesson
      next if disputes_of(payment).any? || Lesson::OPEN_STATUSES.include?(lesson.status)

      trip = payment.status == "charged" && (lesson.status == "completed" || lesson.surcharge_when_no_trip) ? lesson.surcharge_cents : 0
      over = [ payment.surcharge_cents - trip, 0 ].max
      left = payment.left_over_payment&.amount_cents || 0
      "#{title(lesson)}: S$#{over / 100} of the distance charge in the money isn't owed, and S$#{left / 100} is left over" if left < over
    end
  end

  # However often the bank and HiCoach give the same money back, the coach gives back no more in all than was paid (M178):
  # S$80 of an S$80 lesson, of which S$76.12 had come to them.
  def wrong_disputes
    { lesson_id: lessons, group_class_place_id: places }.flat_map do |key, things|
      sums = CoachEarning.where(key => things.select(:id)).group(key).sum(:amount_cents).select { |_, cents| cents.negative? }
      sums.filter_map do |id, cents|
        thing = things.find(id)
        paid = thing.card_payments.select { _1.status == "charged" }.sum { paid_with(_1) }
        fee = paid.positive? ? paid - thing.fee.coach_receives_cents(paid) : 0
        "#{title(thing)}: the coach gave back S$#{-cents / 100.0} more than came to them, and the fee is S$#{fee / 100.0}" if -cents > fee
      end
    end
  end

  # What the bank takes of a place's payment comes first from what the class didn't cost, unless that had gone back to the card
  # already. Only the rest comes off the coach (M148).
  def wrong_held
    CardPayment.where.not(group_class_place_id: nil).where(status: "charged").includes(:card_disputes, :card_refunds).filter_map do |payment|
      taken = payment.card_disputes.select(&:money_taken?).sum(&:amount_cents)
      next if taken.zero?

      held = payment.card_refunds.select { _1.over_class_cost? && !_1.done? }.sum(&:amount_cents)
      off = payment.card_disputes.sum(&:taken_cents)
      due = [ taken - held, 0 ].max
      "#{payment.payer.name}'s bank took S$#{taken / 100} and HiCoach held S$#{held / 100}: S$#{off / 100.0} came off the coach" unless off == due
    end
  end

  # A lesson that went ahead is paid for once: by credit, by card, or owed. One that didn't costs nothing.
  def wrong_lessons(now)
    lessons.where(ends_at: ..now - 1.hour).includes(:cancellation, :unpaid_charge, :credit_uses, :card_payments).flat_map do |lesson|
      credit = lesson.credit_uses.select { _1.status == "used" }.sum(&:minutes)
      card = lesson.card_payments.select { _1.status == "charged" }.sum { paid_with(_1) }
      owed = lesson.unpaid_charge && !lesson.unpaid_charge.paid? ? lesson.unpaid_charge.amount_cents : 0
      outside = lesson.unpaid_charge&.paid_to && credit.zero? ? lesson.unpaid_charge.amount_cents : 0
      # Nothing is charged while the account is switched off, and the hold waits (SwitchedOff).
      next [] if card.zero? && lesson.payer && Identity::Access.refused?(lesson.payer)

      free = %w[declined expired].include?(lesson.status) || (lesson.status == "cancelled" && !lesson.cancellation.charged?)
      # A promo code comes off what the card pays, down to the lowest card payment.
      trip = lesson.status == "completed" || lesson.surcharge_when_no_trip ? lesson.surcharge_cents : 0
      due = free ? 0 : lesson.fee.charge_cents(PromoCodes::Price.after_cents(lesson.promo_code, Lesson.price_cents_for(lesson.rate_cents, lesson.duration_minutes - credit)) + trip)
      wrong = []
      wrong << "#{title(lesson)} is #{lesson.status}, and it is over" unless %w[completed cancelled declined expired].include?(lesson.status)
      wrong << "#{title(lesson)} (#{lesson.status}, #{credit} min of credit) should cost the card #{due}: #{card} charged, #{owed} owed, #{outside} settled outside" if card + owed + outside != due
      wrong << "#{title(lesson)} was free and used credit" if free && credit.positive?
      # One that came from the old app less than 48 hours before it starts goes ahead without a card (M116).
      moved = V1Import.find_by(v2_table: "lessons", v2_id: lesson.id)
      if lesson.cancellation&.reason == "failed_hold" && moved&.booked_for && [ moved.booked_for, lesson.starts_at ].max <= moved.created_at + 48.hours
        wrong << "#{title(lesson)} came from the old app less than 48 hours before, and was cancelled for want of a card"
      end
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
    end + wrong_kept_credit + lessons.where(status: "confirmed").select { |l| l.reserved_credit_minutes != l.credit_uses.reject(&:returned?).sum(&:minutes) }
                 .map { "#{title(_1)} says it reserves #{_1.reserved_credit_minutes} minutes and its credit says otherwise" }
  end

  # Credit whose last day had passed when its lesson was called off (M158, parts 2 and 4). When the coach is the one who
  # cancels, a coach's holiday does, or the coach didn't come, it comes back once, for 4 weeks from that day. When anybody else
  # cancels it doesn't. The bank that has the package's money keeps it from coming back, so those aren't counted.
  def wrong_kept_credit
    lessons.where(status: "cancelled").includes(:cancellation, credit_uses: { credit_batch: { package_purchase: :card_disputes } }).flat_map do |lesson|
      day = lesson.cancellation.cancelled_at.in_time_zone.to_date
      gone = lesson.credit_uses.select { |use| use.status != "used" && use.credit_batch.expires_on < day && use.credit_batch.package_purchase&.card_disputes.to_a.none? }
      due = %w[coach coach_holiday coach_no_show].include?(lesson.cancellation.reason) ? gone.sum(&:minutes) : 0
      kept = CreditBatch.where(lesson: lesson).where.not(kept_from_id: nil).to_a
      wrong = []
      wrong << "#{title(lesson)}, cancelled (#{lesson.cancellation.reason}): #{kept.sum(&:minutes)} minutes that had run out came back, not #{due}" if kept.sum(&:minutes) != due && lesson.credit_uses.all? { _1.credit_batch.package_purchase&.card_disputes.to_a.none? }
      wrong + kept.reject { _1.expires_on == day + 28 }.map { "#{title(lesson)}: what came back lasts until #{_1.expires_on}, not #{day + 28}" }
    end
  end

  def wrong_wallets(now)
    coaches.flat_map do |coach|
      wallet = Coach::Wallet.new(coach, now: now).call
      earned = earnings.where(coach_profile: coach).sum(:amount_cents)
      asked = coach.withdrawals.sum("amount_cents + extra_cents")
      paid = coach.withdrawals.where(status: "paid").sum("amount_cents + extra_cents")
      sent = Payout.where(withdrawal: coach.withdrawals, status: "paid").sum(:amount_cents)
      wrong = []
      wrong << "#{coach.user.name}: #{wallet[:available_cents]} available + #{wallet[:pending_cents]} pending + #{asked} withdrawn is not the #{earned} earned" if wallet[:available_cents] + wallet[:pending_cents] + asked != earned
      wrong << "#{coach.user.name}: #{paid} said to be paid, #{sent} sent" if paid != sent
      wrong + coach.withdrawals.select { _1.payouts.count { |p| p.status != "failed" } > 1 }.map { "#{coach.user.name}: a withdrawal was sent twice" }
    end + (back = @bank.refunds.values.reject { _1[:state] == "FAILED" || _1[:request_id].nil? }.sum { _1[:amount_cents] }
           back == CardRefund.where(status: %w[sent done]).sum(:amount_cents) ? [] : [ "Airwallex sent #{back} back to cards, and HiCoach recorded something else" ]) +
      (at_bank = @bank.payouts.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
           ours = Payout.where.not(status: %w[failed starting]).sum(:amount_cents)
           at_bank == ours ? [] : [ "Airwallex sent #{at_bank}, HiCoach recorded #{ours}" ])
  end

  # The same words, about the same thing, twice.
  def wrong_notices
    # A package bought again, or a payout of the same amount, has the same words: one notice for each.
    bought = PackagePurchase.packages.paid.where(coach_profile: coaches)
    wrong = { "package_bought" => bought.count, "package_renewed" => bought.where.not(renewed_from_id: nil).count,
              "package_bought_by_you" => bought.where(renewed_from_id: nil).count,
              "payout_paid" => Payout.where(status: "paid").count }
            .reject { |kind, times| Notification.where(kind: kind).count == times }.map { |kind, times| "#{kind} was told #{Notification.where(kind: kind).count} times, not #{times}" }
    # Credit a dispute takes is told each time: an hour now, and the same again when a lesson gives an hour up.
    wrong + Notification.where.not(kind: %w[package_bought package_renewed package_bought_by_you payout_paid package_charge_disputed]).group(:user_id, :kind, :lesson_id, :recurring_series_id, :data).having("COUNT(*) > 1").count.map do |(user, kind, lesson, _, data), times|
      "#{User.find(user).name} was told #{kind} #{times} times#{" about #{title(Lesson.find(lesson))}" if lesson}: #{data}"
    end
  end

  # A class that is over with fewer students than it needs, and whose check for that never ran: nobody is charged until staff
  # say whether it was held (M164).
  def to_ask_about(now)
    GroupClass.where(coach_profile: coaches, status: "open", said_held: nil, weather_stopped_at: nil, night_checked_at: nil, window_checked_at: nil, ends_at: ..now)
              .select { |group| group.places.confirmed.count.then { _1.positive? && _1 < group.min_students } }
  end

  def stuck(now)
    wrong = lessons.where(status: %w[waiting_for_coach waiting_for_student], starts_at: ..now).map { "#{title(_1)} still waits for an answer" }
    asked_about = to_ask_about(now)
    listed = GroupClasses::WasHeld.to_ask(now)
    asked_about.each { |group| wrong << "staff aren't asked whether the class of #{group.starts_at.in_time_zone} was held" unless listed.include?(group) }
    wrong.concat(places.where(group_class: asked_about).joins(:card_payments).where(card_payments: { status: "charged" }).map { "#{title(_1)} was charged, and nobody knows whether the class was held" })
    CardPayment.open.includes(:lesson, group_class_place: :group_class).each do |payment|
      over = payment.occasion.ends_at < now - 1.hour || %w[cancelled declined expired].include?(payment.occasion.status)
      # Airwallex took it, and it is on staff's list: its record waits for the bank as before.
      over = false if LeftOverPayment.exists?(card_payment: payment)
      over = false if Identity::Access.refused?(payment.payer) || asked_about.include?(payment.group_class_place&.group_class)
      # A place in a class still owed for: it waits for the student to approve it with their bank, or to pay again.
      over = false if payment.group_class_place && UnpaidCharge.owing.exists?(group_class_place: payment.group_class_place)
      wrong << "#{title(payment.lesson || payment.group_class_place)} is over and S$#{payment.amount_cents / 100} is still #{payment.status}" if over
    end
    ours = CardPayment.where(status: "held").pluck(:intent_id)
    @bank.held.each { |id, cents| wrong << "Airwallex holds #{cents} on a card and HiCoach doesn't know (#{id})" unless ours.include?(id) }
    wrong + PackagePurchase.where(status: "starting", created_at: ..now - 2.days).map { "#{_1.payer.name}'s package never finished" } +
      PackagePurchase.paid.where(coach_profile: coaches, settled_at: nil).joins(:credit_batch).where(credit_batches: { expires_on: ...now.to_date - 1 })
                     .reject { |bought| bought.card_disputes.any?(&:money_taken?) } # the bank has the rest
                     .map { "#{_1.payer.name}'s credit ran out and the coach wasn't paid the rest" } +
      # One that the student's bank stands in the way of is for staff (Disagreements).
      CardRefund.where(status: %w[starting failed], created_at: ..now - 1.day).reject { _1.failed? && _1.card_payment && disputes_of(_1.card_payment).any? }.map { "a refund of #{_1.amount_cents} is #{_1.status}" } +
      GroupClass.where(coach_profile: coaches, status: "open", settled_at: nil, ends_at: ..now - 1.hour)
                .reject { |group| asked_about.include?(group) || group.places.confirmed.any? { Identity::Access.refused?(_1.payer) } }.map { "the class of #{_1.starts_at.in_time_zone} was never settled" }
  end

  # A class nobody is in yet takes no time: it is offered beside others, and the first to be booked closes them.
  def twice_booked
    booked = lessons.where(status: %w[confirmed completed]).pluck(:coach_profile_id, :starts_at, :ends_at) +
             GroupClass.where(coach_profile: coaches, status: "open", id: GroupClassPlace.confirmed.select(:group_class_id)).pluck(:coach_profile_id, :starts_at, :ends_at)
    booked.combination(2).select { |a, b| a[0] == b[0] && a[1] < b[2] && b[1] < a[2] }.map { |a, _| "#{a[1].in_time_zone} is booked twice" }
  end

  # A weekly lesson that runs has one lesson in each week, at that week's time, or a week that is skipped, as far as
  # they are made. One that has ended has no lesson to come, and nobody is asked about it any more.
  def wrong_weeks(now)
    RecurringSeries.where(coach_profile: coaches).includes(:payer).flat_map do |series|
      whose = "#{series.payer&.name || "Nobody"}'s weekly lesson"
      to_come = series.lessons.where(status: Lesson::OPEN_STATUSES, starts_at: now..)
      next to_come.map { "#{whose} is #{series.status}, and #{_1.starts_at.in_time_zone} is still booked" } unless series.status == "active"

      weeks = Series::Occurrences.new(series).between(now, (series.lessons_created_until + 1).in_time_zone)
      weeks.filter_map do |week|
        made = series.lessons.where(series_usual_starts_at: week.usual_starts_at)
        open = made.select { Lesson::OPEN_STATUSES.include?(_1.status) }
        if open.size > 1 then "#{whose} has #{open.size} lessons in the week of #{week.usual_starts_at}"
        elsif made.empty? && week.status != "skipped" then "#{whose} has no lesson in the week of #{week.usual_starts_at}"
        elsif open.any? && week.status == "skipped" then "#{whose} skips #{week.usual_starts_at}, and its lesson is still booked"
        elsif open.any? && open.first.starts_at != week.starts_at then "#{whose} is at #{week.starts_at}, and that week's lesson at #{open.first.starts_at.in_time_zone}"
        end
      end
    end + RescheduleRequest.where(status: "waiting").joins(:lesson).where.not(lessons: { status: "confirmed" }).map { "a move of #{title(_1.lesson)} (#{_1.lesson.status}) still waits for an answer" }
  end

  # Ann's lesson with Mia every Thursday at 10 am from 7 Jan, paid for by a package of 5 hours that renews and has an
  # hour left. Mia has asked to move it to 3 pm for good. What can happen to it: a name, and how.
  def a_weekly_lesson
    bought = buy(@ann, package(5, 40_000), renew: true)
    weekly_asked(@ann, "2027-01-07 10:00")
    series = RecurringSeries.find_by!(payer: @ann)
    later = ->(at = "2027-01-14 10:00") { series.lessons.find_by!(series_usual_starts_at: t(at)) }
    move = Reschedules::Propose.new(@mia, later.call, starts_at: t("2027-01-14 15:00"), scope: "all_later", now: now).call
    off = ->(who) { -> { Admin::AccountSwitches.off(User.find(who), reason: "Asked to", by: User.find(@staff.id), now: now) } }
    { "Ann accepts the new time for all" => -> { Reschedules::Answer.new(RescheduleRequest.find(move.id), by: ann, accept: true, now: now).call },
      "the coach takes it back" => -> { Reschedules::TakeBack.new(RescheduleRequest.find(move.id), by: mia.user, now: now).call },
      "Ann ends it" => -> { Lessons::CancelByStudent.new(ann, later.call, scope: "all_later", now: now).call },
      "the coach ends it" => -> { Lessons::CancelByCoach.new(mia, later.call, reason: "student_asked", scope: "all_later", now: now).call },
      "the coach skips a week" => -> { Coach::SeriesWeekSkip.new(mia, RecurringSeries.find(series.id), date: "2027-01-21", now: now).call },
      "Ann cancels a week" => -> { Lessons::CancelByStudent.new(ann, later.call("2027-01-21 10:00"), scope: "this_lesson", now: now).call },
      "the coach goes on holiday" => -> { Holidays::Set.new(mia, starts_on: Date.new(2027, 1, 20), ends_on: Date.new(2027, 2, 10), now: now).call },
      "Ann goes on holiday" => -> { StudentHolidays::Set.new(ann, learners: [ own(ann) ], starts_on: Date.new(2027, 1, 20), ends_on: Date.new(2027, 2, 10), now: now).call },
      "four weeks ahead" => -> { ExtendSeriesJob.perform_now },
      "the package renews" => -> { RenewPackageJob.perform_now(bought.id) },
      "the holds job" => -> { CardHoldsJob.perform_now },
      "Ben books the new time" => -> { Requests::Book.new(User.find(@ben.id), mia, times: [ t("2027-01-28 15:00") ], now: now).call },
      "the coach books Ben at the usual time" => -> { book_for(@ben, "2027-02-11 10:00") },
      "Ann's account is switched off" => off.(@ann.id), "the coach's account is switched off" => off.(@mia.user_id) }
  end
end
