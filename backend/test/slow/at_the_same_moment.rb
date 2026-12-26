require "test_helper"
require "support/books"

# Two things at the same moment: a job and the student, two students, the student and staff. Each side has its own
# database connection and stops for a moment here and there (after a question to the database, while Airwallex
# answers), so over many tries they meet at every place they can. Then the jobs run until the lesson is well over,
# and the sums are checked (Books): money moved once, one earning, no credit lost, no time booked twice, nothing left
# waiting for ever.
#
# Two of them fail until what is right is built: a package that renews, by its job or the hourly one, beside "a new card".
#
# With 15 tries of each, the pairs of either_order take about 12 hours and the rest about 6, so its name doesn't end in _test and the normal run leaves it out. Run it by hand:
#
#   bin/rails test test/slow/at_the_same_moment.rb
#   TRIES=100 bin/rails test test/slow/at_the_same_moment.rb -i /withdraws/
#   TELL=1 bin/rails test test/slow/at_the_same_moment.rb                       # prints what each side was answered
#   ALL=1 bin/rails test test/slow/at_the_same_moment.rb                        # goes on after an ending of either_order that is neither, and counts them
#
# The ones that must never break again, held at the very moment that matters, are in the normal run
# (test/services/at_the_same_moment_test.rb, and the *_locks_test.rb beside their services).
class AtTheSameMoment < ActiveSupport::TestCase
  include Books

  self.use_transactional_tests = false

  TRIES = ENV.fetch("TRIES", "15").to_i
  # What the app says no with. Any other error is a fault, a deadlock too.
  REFUSALS = [ Requests::Refused, Admin::Refused, Identity::Access::Refused, Payments::Unavailable, Family::NotTheirs ].freeze

  # Airwallex, a little way off: each question takes a moment to get there and its answer a moment to come back.
  class FarBank < Bank
    LOCK = Monitor.new

    Payments::Fake.public_instance_methods(false).grep_v(/=|captured|refunds|payouts|held\z|dispute_becomes|complete_setup|approve/).each do |name|
      define_method(name) do |*args, **options|
        AtTheSameMoment.pause(0.03)
        LOCK.synchronize { super(*args, **options) }.tap { AtTheSameMoment.pause(0.03) }
      end
    end
  end

  # A job asked for starts on its own connection, as a worker picks it up.
  class Workers
    def initialize(test) = @test = test
    def enqueue(job) = @test.side("a job (#{job.class.name})") { ActiveJob::Base.execute(job.serialize) }
    def enqueue_at(*) = nil
    def enqueue_after_transaction_commit? = false
    def stopping? = false
  end

  # Only the sides stop here and there, not the test's own thread.
  def self.pause(longest) = (sleep(rand * longest) if Thread.current[:at_the_same_moment])

  # A world, and what can happen in it at the same moment. Each pair of those is a test, and each with itself.
  # ends: when everything about it is over. now: when the pair happens, once `world` is made at `at`.
  # `world` answers { what happens => something to do }.
  def self.moments(name, happens:, at:, now: at, ends:, &world)
    happens.repeated_combination(2).each do |first, second|
      test "#{name}: #{first} | #{second}" do
        @told = Hash.new(0)
        TRIES.times do |i|
          srand(Minitest.seed + i)
          try(at, now, ends, [ first, second ], &world)
          break if @wrong.any?
        end
        puts "#{name}: #{first} | #{second}\n#{@told.map { |what, times| "    #{times} x #{what}" }.join("\n")}" if ENV["TELL"]
        assert_empty @wrong, @wrong.join("\n")
      end
    end
  end

  # The same, for what two people can do whose order matters: each pair is first done one after the other, both ways round.
  # At the same moment it has to end as one of those two did, in every booking, payment, hour of credit and cent.
  # One that was refused can also have changed nothing: it then ends as the other does by itself.
  # with: only the pairs that have one of these in them. but: { pair => why it may end in a third way }: only its sums are checked.
  def self.either_order(name, happens:, at:, ends:, with: happens, now: at, but: {}, &world)
    happens.repeated_combination(2).select { |pair| (pair & with).any? }.each do |first, second|
      test "#{name}: #{first} | #{second}" do
        @told = Hash.new(0)
        in_turn = [ [ first, second ], [ second, first ] ].uniq.to_h do |pair|
          try(at, now, ends, pair, together: false, &world)
          [ how_it_ended, pair.join(", then ") ]
        end
        assert_empty @wrong, "one after the other: #{@wrong.join("\n")}"
        ended = Hash.new(0)
        TRIES.times do |i|
          srand(Minitest.seed + i)
          told = @told.dup
          try(at, now, ends, [ first, second ], late: 0.4, &world)
          break if @wrong.any?
          this_time = how_it_ended
          next ended[in_turn[this_time]] += 1 if in_turn.key?(this_time)
          next ended["another way"] += 1 if but.key?([ first, second ])

          answers = @told.reject { |what, times| told[what] == times }.keys
          refused = [ first, second ].uniq.select { |act| answers.any? { _1.start_with?("#{act}: ") } }
          if refused.any?
            try(at, now, ends, [ first, second ] - refused, together: false, &world)
            next ended["as if not pressed: #{refused.join(', ')}"] += 1 if how_it_ended == this_time
          end
          ended["neither"] += 1
          @wrong << "neither one after the other (#{answers.join('; ')}):\n#{differs(this_time, in_turn)}"
          break unless ENV["ALL"]
        end
        puts "#{name}: #{first} | #{second} #{ended}\n#{@told.map { |what, times| "    #{times} x #{what}" }.join("\n")}" if ENV["TELL"]
        assert_empty @wrong, @wrong.tally.map { |what, times| "#{times} x #{what}" }.join("\n")
      end
    end
  end

  setup do
    @wrong = []
    @queue_was = ActiveJob::Base.queue_adapter
    Rails.error.subscribe(@errors = Errors.new)
    @listening = ActiveSupport::Notifications.subscribe("sql.active_record") { self.class.pause(0.01) if rand < 0.4 }
  end

  teardown do
    ActiveSupport::Notifications.unsubscribe(@listening)
    Rails.error.unsubscribe(@errors)
    Payments.gateway = Places.finder = Trips.meter = nil
    ActiveJob::Base.queue_adapter = @queue_was
    empty_the_database
  end

  # Does it on its own connection.
  def side(name, &work)
    thread = Thread.new do
      Thread.current[:at_the_same_moment] = true
      Rails.application.executor.wrap do
        work.call
        @told["#{name} went through"] += 1
      rescue *REFUSALS => e
        @told["#{name}: #{e.message}"] += 1
      end
    rescue StandardError => e
      @wrong << "#{name} stopped with #{e.class}: #{e.message.lines.first(3).join} #{e.backtrace.grep(/app\//).first(4).join(' < ')}"
    end
    @sides << thread
  end


  # --- a lesson that is still to come ----------------------------------------------------------------

  LESSON = [ "the holds job", "the charging job", "the student cancels", "the coach cancels", "the coach accepts a move", "a new card",
             "Airwallex's message", "credit is bought", "the account is switched off", "the student closes the account" ].freeze

  # Ann's lesson with Mia, S$80 held if it is within 6 days. Ann has asked to move it 4 hours later.
  def ann_with_a_lesson(start = "2027-01-07 10:00")
    @ann = student("Ann")
    booked(@ann, start)
    later = t(start) + 4.hours
    asked = Reschedules::Ask.new(@ann, the_lesson, times: [ later ], now: now).call
    lesson_acts.merge("the coach accepts a move" => -> { Reschedules::Answer.new(RescheduleRequest.find(asked.id), by: @mia.user, accept: true, now: now, starts_at: later).call })
  end

  def the_lesson = Lesson.find_by!(payer_id: @ann.id)
  def ann = User.find(@ann.id)
  def mia = CoachProfile.find(@mia.id)

  def lesson_acts
    intent = the_lesson.card_payments.last&.intent_id
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    link = PackageLink.create!(coach_profile: @mia, package: package(2, 16_000))
    { "the holds job" => -> { CardHoldsJob.perform_now },
      "the charging job" => -> { CardChargesJob.perform_now },
      "the student cancels" => -> { Lessons::CancelByStudent.new(ann, the_lesson, scope: "this_lesson", now: now).call },
      "the coach cancels" => -> { Lessons::CancelByCoach.new(mia, the_lesson, reason: "student_asked", scope: "this_lesson", now: now).call },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) },
      "Airwallex's message" => -> { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call },
      "credit is bought" => -> { Packages::Buy.new(PackageLink.find(link.id), ann, now: now, auto_renew: false).call },
      "the account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the student closes the account" => -> { Identity::CloseAccount.new(ann, now: now).close!("CLOSE") } }
  end

  moments("two days before", happens: LESSON, at: "2027-01-05 09:00", ends: "2027-01-07 15:00") { ann_with_a_lesson }
  moments("an hour before", happens: LESSON, at: "2027-01-05 09:00", now: "2027-01-07 09:00", ends: "2027-01-07 15:00") { ann_with_a_lesson }

  # The holds job asks for the hold for the first time.
  FIRST_HOLD = (LESSON - [ "Airwallex's message", "the charging job" ]).freeze
  moments("six days before", happens: FIRST_HOLD, at: "2027-01-05 09:00", now: "2027-01-07 10:00", ends: "2027-01-13 15:00") { ann_with_a_lesson("2027-01-13 10:00") }
  moments("six days before, and her bank asks first", happens: FIRST_HOLD, at: "2027-01-05 09:00", now: "2027-01-07 10:00", ends: "2027-01-13 15:00") do
    ann_with_a_lesson("2027-01-13 10:00").tap { @bank.asks_first << @ann.airwallex_customer_id }
  end

  # --- a lesson that has just ended --------------------------------------------------------------------

  ENDED = [ "the charging job", "the holds job", "the coach didn't turn up", "the coach says rain stopped it", "Airwallex's message", "a new card",
            "credit is bought", "the account is switched off", "the student disagrees", "the minute's job" ].freeze

  # The report of a second ago gets there as the charging job runs.
  def ann_after_a_lesson(declined: false)
    @ann = student("Ann")
    booked(@ann, "2027-01-07 10:00")
    acts = lesson_acts
    @bank.declines << @ann.airwallex_customer_id if declined
    acts.merge(
      "the coach didn't turn up" => -> { NoShows::Report.new(ann, the_lesson, now: now - 1).call },
      "the coach says rain stopped it" => -> { Weather::Report.new(mia, the_lesson, stopped_at: t("2027-01-07 10:30"), now: now - 1).call },
      "the student disagrees" => -> { Disagreements::Write.new(the_lesson, user: ann, side: "student", text: "It was half an hour.", now: now).call },
      "the minute's job" => -> { LapseRequestsJob.perform_now }
    )
  end

  moments("as it ends", happens: ENDED, at: "2027-01-05 09:00", now: "2027-01-07 11:00", ends: "2027-01-09 12:00") { ann_after_a_lesson }

  # --- a lesson that is owed for -------------------------------------------------------------------------

  OWED = [ "the charging job", "the holds job", "pay now", "a new card", "Airwallex's message", "she approves it", "staff mark it paid to HiCoach",
           "staff mark it paid to the coach", "staff cover the coach", "the credit renews", "staff decide for her", "the account is switched off" ].freeze

  def ann_owes
    @ann = student("Ann")
    booked(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:00")
    # The bank drops the hold and wants her to approve the next.
    @bank.intent_becomes(the_lesson.card_payments.sole.intent_id, "CANCELLED")
    @bank.asks_first << @ann.airwallex_customer_id
    CardChargesJob.perform_now
    owed = UnpaidCharge.find_by!(lesson: the_lesson)
    Disagreements::Write.new(the_lesson, user: ann, side: "student", text: "The court was shut.", now: now).call
    travel_to t("2027-01-07 12:00")
    intent = Payments::Approval.new(the_lesson, @ann, now: now).start[:intent_id]
    @bank.approve(intent)
    @bank.asks_first.clear
    old = PackagePurchase.create!(package: package(2, 16_000), coach_profile: @mia, sport: @tennis, payer: @ann, hours: 2, price_cents: 16_000, expiry_weeks: 52,
                                  payout: "per_lesson", status: "failed")
    # That package renews, and its credit pays what is owed.
    renewal = PackagePurchase.create!(old.attributes.except("id").merge(status: "starting", renewed_from_id: old.id, auto_renew: true,
                                                                        intent_id: @bank.create_payment(customer_id: @ann.airwallex_customer_id, amount_cents: 16_000, order_id: "x")))
    @bank.confirm_hold(renewal.intent_id, customer_id: @ann.airwallex_customer_id, consent_id: ann.payment_cards.active.first.consent_id)
    staff = ->(&act) { -> { act.call(UnpaidCharge.find(owed.id), User.find(@staff.id)) } }
    lesson_acts.merge(
      "pay now" => -> { Student::CardPage.pay(ann, now: now) },
      "Airwallex's message" => -> { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call },
      "she approves it" => -> { Payments::Approval.new(the_lesson, ann, now: now).finish(intent) },
      "staff mark it paid to HiCoach" => staff.() { |charge, by| Payments::Unpaid.mark_paid(charge, to: "hicoach", by: by, now: now) },
      "staff mark it paid to the coach" => staff.() { |charge, by| Payments::Unpaid.mark_paid(charge, to: "coach", by: by, now: now) },
      "staff cover the coach" => staff.() { |charge, by| Payments::Unpaid.cover(charge, by: by, now: now) },
      "staff decide for her" => staff.() { |charge, by| Disagreements::Decide.new(charge.lesson.disagreement, choice: "refunded-60", decision: "It was.", by: by, now: now).call },
      "the credit renews" => -> { Packages::Buy.settle(PackagePurchase.find(renewal.id), now: now) }
    )
  end

  moments("while it is owed", happens: OWED, at: "2027-01-05 09:00", now: "2027-01-07 12:00", ends: "2027-01-09 12:00") { ann_owes }

  # --- a late cancellation, being charged ------------------------------------------------------------------

  CANCELLED_LATE = [ "the charging job", "the holds job", "Airwallex's message", "a new card", "the coach gives it back", "credit is bought", "the account is switched off" ].freeze

  def ann_cancelled_late
    @ann = student("Ann")
    booked(@ann, "2027-01-07 10:00")
    acts = lesson_acts
    travel_to t("2027-01-07 09:00")
    acts.fetch("the student cancels").call
    acts.merge("the coach gives it back" => -> { Waivers::Set.new(mia, the_lesson, minutes: 60, now: now).call })
  end

  moments("cancelled late", happens: CANCELLED_LATE, at: "2027-01-05 09:00", now: "2027-01-07 09:00", ends: "2027-01-07 15:00") { ann_cancelled_late }

  # --- a request that waits for the coach --------------------------------------------------------------------

  WAITING = [ "the coach accepts", "the coach declines", "the student takes it back", "it runs out", "the coach accepts Ben's", "the coach books Cat then", "the holds job",
              "a new card", "the account is switched off", "the coach's account is switched off", "Ann asks again", "a class is made then" ].freeze

  def requests_waiting
    @ann, @ben, @cat = %w[Ann Ben Cat].map { student(_1) }
    ask(@ann, "2027-01-07 10:00")
    ask(@ben, "2027-01-07 10:30")
    given = { minutes: 60, source: "package", added_at: now, expires_on: Date.new(2027, 12, 1) }
    CreditBatch.create!(payer: @cat, coach_profile: @mia, sport: @tennis, **given)
    bens = Lesson.find_by!(payer: @ben)
    lesson_acts.merge(
      "the coach accepts" => -> { Requests::AcceptBooking.new(mia, the_lesson, now: now - 1).call },
      "the coach declines" => -> { Requests::DeclineBooking.new(mia, the_lesson, now: now - 1).call },
      "the student takes it back" => -> { Requests::TakeBack.new(ann, the_lesson, now: now - 1).call },
      "it runs out" => -> { LapseRequestsJob.perform_now },
      "the coach accepts Ben's" => -> { Requests::AcceptBooking.new(mia, Lesson.find(bens.id), now: now - 1).call },
      "the coach books Cat then" => -> { book_for(@cat, "2027-01-07 10:00") },
      "a class is made then" => -> { class_at("2027-01-07 10:00") },
      "Ann asks again" => -> { ask(ann, "2027-01-07 10:00") },
      "the coach's account is switched off" => -> { Admin::AccountSwitches.off(mia.user, reason: "Asked to", by: User.find(@staff.id), now: now) }
    )
  end

  # The coach books one hour for a student.
  def class_at(start, capacity: 4)
    params = { starts_at: t(start).iso8601, duration_minutes: 60, repeats: false, location_name: "Kallang Tennis Centre", capacity: capacity, min_students: 2,
               rates: (2..capacity).map { { students: _1, hourly_rate_cents: _1 == 3 && @three_pay || 6000 } } }
    GroupClasses::Create.new(mia, ActionController::Parameters.new(params), now: now).call
  end

  moments("a request waits", happens: WAITING, at: "2027-01-05 09:00", now: "2027-01-07 09:00", ends: "2027-01-07 13:00") { requests_waiting }

  # --- a free time ---------------------------------------------------------------------------------------------

  FREE = [ "Ann asks", "Ann asks for half past", "Ben asks", "the coach books Cat", "the coach books Cat weekly", "a class is made", "Dan's move is accepted" ].freeze

  def a_free_time
    @ann, @ben, @cat, @dan = %w[Ann Ben Cat Dan].map { student(_1) }
    CreditBatch.create!(payer: @cat, coach_profile: @mia, sport: @tennis, minutes: 60, source: "package", added_at: now, expires_on: Date.new(2027, 12, 1))
    booked(@dan, "2027-01-08 10:00")
    move = Reschedules::Ask.new(@dan, Lesson.find_by!(payer: @dan), times: [ t("2027-01-07 10:00") ], now: now).call
    # What was asked for is accepted, once both sides are done.
    @after = lambda do
      Lesson.where(status: "waiting_for_coach").each { |lesson| Requests::AcceptBooking.new(mia, lesson, now: now).call rescue Requests::Refused }
      []
    end
    { "Ann asks" => -> { ask(ann, "2027-01-07 10:00") },
      "Ann asks for half past" => -> { ask(ann, "2027-01-07 10:30") },
      "Ben asks" => -> { ask(User.find(@ben.id), "2027-01-07 10:00") },
      "the coach books Cat" => -> { book_for(@cat, "2027-01-07 10:00") },
      "the coach books Cat weekly" => -> { book_for(@cat, "2027-01-07 10:30", weekly: true) },
      "a class is made" => -> { class_at("2027-01-07 10:00") },
      "Dan's move is accepted" => -> { Reschedules::Answer.new(RescheduleRequest.find(move.id), by: mia.user, accept: true, now: now, starts_at: t("2027-01-07 10:00")).call } }
  end

  moments("a free time", happens: FREE, at: "2027-01-05 09:00", ends: "2027-01-08 13:00") { a_free_time }

  # --- the last place in a class --------------------------------------------------------------------------------

  CLASS = [ "Ann joins", "Ben joins", "the list gives the place", "Cat leaves the list", "Dan leaves", "the coach cancels the class", "the class job", "the small class check",
            "the account is switched off", "a new card", "Airwallex's message" ].freeze

  # A class of 3 (on Thu 7 Jan at 10 am unless @on says) with Dan and Eve in it, and Cat waiting for a place that has just opened.
  def class_with_a_place
    @ann, @ben, @cat, @dan, @eve, @fay = %w[Ann Ben Cat Dan Eve Fay].map { student(_1) }
    @class = class_at(@on || "2027-01-07 10:00", capacity: 3)
    join(@class, @dan, @eve, @fay)
    GroupClasses::JoinWaitingList.new(@class, @cat, way: "automatic", now: now, myself: true).call if @cats_in_line
    GroupClassPlace.find_by!(payer: @fay).then do |place|
      place.card_payments.each { Payments::ReleaseHold.new(_1, now: now).call }
      place.update_columns(status: "cancelled", cancelled_at: now)
    end
    held = GroupClassPlace.find_by!(payer: @dan).card_payments.last
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    group = -> { GroupClass.find(@class.id) }
    joins = ->(user) { -> { GroupClasses::Join.new(group.call, User.find(user.id), now: now, myself: true).call } }
    leaves = ->(user) { -> { GroupClasses::Leave.new(group.call, User.find(user.id), learner_id: own(user).id, scope: "this_class", now: now).call } }
    { "Ann joins" => joins.(@ann), "Ben joins" => joins.(@ben), "Dan leaves" => leaves.(@dan),
      "the list gives the place" => -> { GiveClassPlacesJob.perform_now(@class.id) },
      "Cat leaves the list" => -> { GroupClasses::WaitingList.leave(group.call, User.find(@cat.id), own(@cat).id, now: now) },
      "the coach cancels the class" => -> { GroupClasses::Cancel.new(mia, group.call, scope: "this_class", reason: "other", now: now).call },
      "the class job" => -> { ClassPaymentsJob.perform_now },
      "the small class check" => -> { CancelSmallClassesJob.perform_now },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) },
      "Airwallex's message" => -> { Payments::Sync.new(CardPayment.find(held.id), now: now).call },
      "the account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) } }
  end

  moments("the last place", happens: CLASS, at: "2027-01-05 09:00", ends: "2027-01-07 13:00") { class_with_a_place }
  moments("the last place, with a line", happens: CLASS, at: "2027-01-05 09:00", ends: "2027-01-07 13:00") do
    @cats_in_line = true
    class_with_a_place
  end

  # Three are in it, and their cards are held for the first time.
  moments("a class, six days before", happens: [ "the class job", "Dan leaves", "the coach cancels the class", "Ann joins", "Dan's account is switched off" ],
                                      at: "2027-01-01 09:00", now: "2027-01-02 10:00", ends: "2027-01-08 13:00") do
    @on = "2027-01-08 10:00"
    class_with_a_place.merge("Dan's account is switched off" => -> { Admin::AccountSwitches.off(User.find(@dan.id), reason: "Asked to", by: User.find(@staff.id), now: now) })
  end

  moments("a class, six days before, and Dan's bank asks first", happens: [ "the class job", "Dan leaves", "the coach cancels the class", "Ann joins" ],
                                      at: "2027-01-01 09:00", now: "2027-01-02 10:00", ends: "2027-01-08 13:00") do
    @on = "2027-01-08 10:00"
    class_with_a_place.tap { @bank.asks_first << @dan.airwallex_customer_id }
  end

  # --- a class that has just ended -------------------------------------------------------------------------------

  CLASS_ENDED = [ "the class job", "Airwallex's message", "pay now", "a new card", "the account is switched off", "staff mark it paid to HiCoach", "staff cover the coach" ].freeze

  # Ann's card is refused at the class's end; Ben's and Cat's are taken by the job.
  def class_ended
    @ann, @ben, @cat = %w[Ann Ben Cat].map { student(_1) }
    @class = class_at("2027-01-07 10:00", capacity: 3)
    join(@class, @ann, @ben, @cat)
    place = GroupClassPlace.find_by!(payer: @ann)
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    travel_to t("2027-01-07 11:00")
    @bank.intent_becomes(place.card_payments.sole.intent_id, "CANCELLED")
    @bank.declines << @ann.airwallex_customer_id
    GroupClasses::Settle.new(@class.reload, now: now).then { |settle| settle.send(:finish, place) }
    @bank.declines.clear
    owed = UnpaidCharge.find_by!(group_class_place: place)
    held = GroupClassPlace.find_by!(payer: @ben).card_payments.sole
    { "the class job" => -> { ClassPaymentsJob.perform_now },
      "Airwallex's message" => -> { Payments::Sync.new(CardPayment.find(held.id), now: now).call },
      "pay now" => -> { Student::CardPage.pay(ann, now: now) },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) },
      "staff mark it paid to HiCoach" => -> { Payments::Unpaid.mark_paid(UnpaidCharge.find(owed.id), to: "hicoach", by: User.find(@staff.id), now: now) },
      "staff cover the coach" => -> { Payments::Unpaid.cover(UnpaidCharge.find(owed.id), by: User.find(@staff.id), now: now) },
      "the account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) } }
  end

  moments("a class ends", happens: CLASS_ENDED, at: "2027-01-05 09:00", now: "2027-01-07 11:00", ends: "2027-01-07 13:00") { class_ended }

  # --- the coach's money --------------------------------------------------------------------------------------------

  WALLET = [ "the coach withdraws", "staff send the payouts", "the payouts job", "a bank takes a payment back", "a bank takes a package back", "a bank gives it back", "the charging job",
             "staff hold the payout", "a new bank account", "the coach's account is switched off", "the coach closes the account" ].freeze

  # Mia asked for what Eve's package brought, and Ann's and Ben's lessons can be withdrawn since. Ben's bank had
  # taken his payment back, and gives it back.
  def money_to_pay_out
    @ann, @ben, @eve = %w[Ann Ben Eve].map { student(_1) }
    booked(@ann, "2027-01-05 10:00")
    booked(@ben, "2027-01-06 10:00")
    link = PackageLink.create!(coach_profile: @mia, package: package(4, 32_000, payout: "upfront"))
    bought = Packages::Buy.new(link, @eve, now: now, auto_renew: false).call
    asked = Coach::Withdraw.new(@mia, now: now).call
    [ "2027-01-05 11:00", "2027-01-06 11:00" ].each do |over|
      travel_to t(over)
      CardChargesJob.perform_now
    end
    @before_payouts&.call
    travel_to t("2027-01-10 09:00")
    @bank.dispute_becomes("dst_ann", intent_id: the_lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    @bank.dispute_becomes("dst_eve", intent_id: bought.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 32_000)
    @bank.dispute_becomes("dst_ben", intent_id: Lesson.find_by!(payer: @ben).card_payments.sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    Payments::Chargeback.new("dst_ben", now: now).call
    @bank.dispute_becomes("dst_ben", intent_id: Lesson.find_by!(payer: @ben).card_payments.sole.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
    { "the coach withdraws" => -> { Coach::Withdraw.new(mia, now: now).call },
      "staff send the payouts" => -> { Payouts::Approve.new(staff: User.find(@staff.id), now: now).call },
      "the payouts job" => -> { PayoutsJob.perform_now },
      "a bank takes a payment back" => -> { Payments::Chargeback.new("dst_ann", now: now).call },
      "a bank takes a package back" => -> { Payments::Chargeback.new("dst_eve", now: now).call },
      "a bank gives it back" => -> { Payments::Chargeback.new("dst_ben", now: now).call },
      "the charging job" => -> { CardChargesJob.perform_now },
      "staff hold the payout" => -> { Payouts::Hold.new(Withdrawal.find(asked.id), by: User.find(@staff.id), now: now).hold!("Look at this first") },
      "a new bank account" => -> { Coach::SaveBankAccount.new(mia, bank: "dbs", account_number: "0099887766", account_name: "Mia Seah", now: now).call },
      "the coach's account is switched off" => -> { Admin::AccountSwitches.off(mia.user, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the coach closes the account" => -> { Identity::CloseAccount.new(mia.user, now: now).close!("CLOSE") } }
  end

  moments("the coach's money", happens: WALLET, at: "2027-01-04 09:00", now: "2027-01-10 09:00", ends: "2027-01-10 12:00") { money_to_pay_out }

  # --- the last hour of credit ---------------------------------------------------------------------------------------

  CREDIT = [ "Ann asks for one lesson", "Ann asks for another", "the coach books her", "she cancels a lesson", "the hourly job", "the package renews", "she buys the package by hand", "she buys it on another link",
             "she turns renewing off", "her bank takes the package back", "the charging job", "the coach moves a lesson", "the account is switched off", "the student closes the account" ].freeze

  # Ann has 2 hours for S$160 which renew, one of them reserved for Fri 8 Jan at 10 am.
  def an_hour_left
    @ann = student("Ann")
    hours = package(2, 16_000)
    bought = buy(@ann, hours, renew: true)
    booked(@ann, "2027-01-08 10:00")
    links = Array.new(2) { PackageLink.create!(coach_profile: @mia, package: hours).id }
    @bank.dispute_becomes("dst_ann", intent_id: bought.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 16_000)
    friday = -> { Lesson.find_by!(payer_id: @ann.id, starts_at: [ t("2027-01-08 10:00"), t("2027-01-08 15:00") ]) }
    { "Ann asks for one lesson" => -> { ask(ann, "2027-01-07 10:00") },
      "Ann asks for another" => -> { ask(ann, "2027-01-07 14:00") },
      "the coach books her" => -> { book_for(@ann, "2027-01-07 17:00") },
      "she cancels a lesson" => -> { Lessons::CancelByStudent.new(ann, friday.call, scope: "this_lesson", now: now).call },
      "the hourly job" => -> { PackageCreditsJob.perform_now },
      "the package renews" => -> { RenewPackageJob.perform_now(bought.id) },
      "she buys the package by hand" => -> { Packages::Buy.new(PackageLink.find(links.first), ann, now: now, **yes_another(hours, @ann)).call },
      "she buys it on another link" => -> { Packages::Buy.new(PackageLink.find(links.last), ann, now: now, **yes_another(hours, @ann)).call },
      "she turns renewing off" => -> { Packages::AutoRenew.off(PackagePurchase.find(bought.id)) },
      "her bank takes the package back" => -> { Payments::Chargeback.new("dst_ann", now: now).call },
      "the charging job" => -> { CardChargesJob.perform_now },
      "the coach moves a lesson" => -> { Reschedules::Propose.new(mia, friday.call, starts_at: t("2027-01-08 15:00"), now: now).call },
      "the account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the student closes the account" => -> { Identity::CloseAccount.new(ann, now: now).close!("CLOSE") } }
  end

  moments("an hour of credit", happens: CREDIT, at: "2027-01-05 09:00", ends: "2027-01-08 17:00") { an_hour_left }

  # The same, with both hours reserved: the package is about to renew.
  NONE_LEFT = (CREDIT - [ "Ann asks for another" ]).freeze
  moments("no credit left", happens: NONE_LEFT, at: "2027-01-05 09:00", ends: "2027-01-08 17:00") do
    an_hour_left.tap do
      finish
      # Without the job that booking the last hour asks for: it is one of the sides.
      workers = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :test
      booked(@ann, "2027-01-08 12:00")
      ActiveJob::Base.queue_adapter = workers
    end
  end

  # --- a weekly lesson -----------------------------------------------------------------------------------------------

  WEEKLY = [ "Ann accepts the new time for all", "the coach takes it back", "Ann ends it", "the coach ends it", "the coach skips a week", "Ann cancels a week",
             "the coach goes on holiday", "Ann goes on holiday", "four weeks ahead", "the package renews", "the holds job", "Ben books the new time", "the coach books Ben at the usual time",
             "Ann's account is switched off", "the coach's account is switched off" ].freeze

  moments("a weekly lesson", happens: WEEKLY, at: "2027-01-05 09:00", now: "2027-01-12 09:00", ends: "2027-02-18 18:00") do
    @ann, @ben = %w[Ann Ben].map { student(_1) }
    a_weekly_lesson
  end

  # --- two parents ---------------------------------------------------------------------------------------------------

  PARENTS = [ "Lisa cancels", "Tom cancels", "Lisa accepts the move", "Tom accepts the move", "Tom declines the move", "the coach takes the move back", "the coach cancels", "Tom asks to move it",
              "the holds job", "Lisa's account is switched off", "Tom's account is switched off" ].freeze

  # Chloe's lesson, which Lisa pays for. Mia asks to move it, and either parent can answer.
  def two_parents
    @ann, @tom = %w[Lisa Tom].map { student(_1) }
    chloe = Learner.create!(name: "Chloe Tan")
    [ @ann, @tom ].each { GuardianLink.create!(parent: _1, learner: chloe) }
    Requests::Book.new(@ann, @mia, times: [ t("2027-01-07 10:00") ], learner_id: chloe.id, now: now).call
    Requests::AcceptBooking.new(@mia, the_lesson, now: now).call
    move = Reschedules::Propose.new(@mia, the_lesson, starts_at: t("2027-01-07 15:00"), now: now).call
    tom = -> { User.find(@tom.id) }
    cancels = ->(who) { -> { Lessons::CancelByStudent.new(who.call, the_lesson, scope: "this_lesson", now: now).call } }
    answers = ->(who, yes) { -> { Reschedules::Answer.new(RescheduleRequest.find(move.id), by: who.call, accept: yes, now: now, starts_at: (t("2027-01-07 15:00") if yes)).call } }
    { "Lisa cancels" => cancels.(method(:ann)), "Tom cancels" => cancels.(tom),
      "Lisa accepts the move" => answers.(method(:ann), true), "Tom accepts the move" => answers.(tom, true), "Tom declines the move" => answers.(tom, false),
      "the coach takes the move back" => -> { Reschedules::TakeBack.new(RescheduleRequest.find(move.id), by: mia.user, now: now).call },
      "the coach cancels" => -> { Lessons::CancelByCoach.new(mia, the_lesson, reason: "student_asked", scope: "this_lesson", now: now).call },
      "Tom asks to move it" => -> { Reschedules::Ask.new(tom.call, the_lesson, times: [ t("2027-01-07 17:00") ], now: now).call },
      "the holds job" => -> { CardHoldsJob.perform_now },
      "Lisa's account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "Tom's account is switched off" => -> { Admin::AccountSwitches.off(tom.call, reason: "Asked to", by: User.find(@staff.id), now: now) } }
  end

  moments("two parents, late", happens: PARENTS, at: "2027-01-05 09:00", now: "2027-01-07 08:00", ends: "2027-01-07 18:00") { two_parents }
  moments("two parents, early", happens: PARENTS, at: "2027-01-05 09:00", ends: "2027-01-07 18:00") { two_parents }

  # --- the day before, the coach's own reasons, and a child on two lists ------------------------------------

  CHLOE = [ "Lisa cancels", "Tom sets a holiday", "Tom takes Chloe off his list", "Lisa takes Chloe off her list", "Lisa removes Tom", "Tom books for her", "Tom joins a class for her",
            "Tom accepts the move", "the coach cancels", "the coach goes on holiday", "the coach takes the move back" ].freeze

  # Chloe's lesson tomorrow morning, which Lisa pays for and is past free cancellation. Mia asks to move it.
  def chloe_tomorrow
    @ann, @tom = %w[Lisa Tom].map { student(_1) }
    chloe = Learner.create!(name: "Chloe Tan", birth_year: 2016)
    GuardianLink.create!(parent: @ann, learner: chloe)
    GuardianLink.create!(parent: @tom, learner: chloe, invited_by: @ann)
    Requests::Book.new(@ann, @mia, times: [ t("2027-01-07 10:00") ], learner_id: chloe.id, now: now).call
    Requests::AcceptBooking.new(@mia, the_lesson, now: now).call
    move = Reschedules::Propose.new(@mia, the_lesson, starts_at: t("2027-01-07 15:00"), now: now).call
    friday = group_class("2027-01-08 10:00", weekly: false)
    tom = -> { User.find(@tom.id) }
    her = -> { Learner.find(chloe.id) }
    @after = -> { chloe_wrong(chloe) }
    { "Lisa cancels" => -> { Lessons::CancelByStudent.new(ann, the_lesson, scope: "this_lesson", now: now).call },
      "Tom sets a holiday" => -> { StudentHolidays::Set.new(tom.call, learners: [ her.call ], starts_on: Date.new(2027, 1, 7), ends_on: Date.new(2027, 1, 8), now: now).call },
      "Tom takes Chloe off his list" => -> { Children.remove(tom.call, her.call) },
      "Lisa takes Chloe off her list" => -> { Children.remove(ann, her.call) },
      "Lisa removes Tom" => -> { ParentLinks.remove(ann, her.call, @tom.id, now: now) },
      "Tom books for her" => -> { Requests::Book.new(tom.call, mia, times: [ t("2027-01-07 12:00") ], learner_id: chloe.id, now: now).call },
      "Tom joins a class for her" => -> { GroupClasses::Join.new(GroupClass.find(friday.id), tom.call, now: now, child_names: [ "Chloe Tan" ], child_birth_years: [ 2016 ]).call },
      "Tom accepts the move" => -> { Reschedules::Answer.new(RescheduleRequest.find(move.id), by: tom.call, accept: true, now: now, starts_at: t("2027-01-07 15:00")).call },
      "the coach cancels" => -> { Lessons::CancelByCoach.new(mia, the_lesson, reason: "other", scope: "this_lesson", now: now).call },
      "the coach goes on holiday" => -> { Holidays::Set.new(mia, starts_on: Date.new(2027, 1, 7), ends_on: Date.new(2027, 1, 7), now: now).call },
      "the coach takes the move back" => -> { Reschedules::TakeBack.new(RescheduleRequest.find(move.id), by: mia.user, now: now).call } }
  end

  # Lisa pays, so she is always a parent; a penalty point is for a lesson the coach cancelled, and never two.
  def chloe_wrong(chloe)
    wrong = []
    wrong << "Lisa pays for Chloe and isn't her parent" unless GuardianLink.exists?(parent: @ann, learner: chloe)
    given = Lesson.where(status: "cancelled").count { _1.cancellation.inside_window && %w[coach coach_holiday].include?(_1.cancellation.reason) }
    wrong << "#{PenaltyPoint.count} penalty points for #{given} late cancellations by the coach" if PenaltyPoint.count != [ given, 1 ].min
    wrong
  end

  moments("Chloe's lesson tomorrow", happens: CHLOE, at: "2027-01-05 09:00", now: "2027-01-06 15:00", ends: "2027-01-08 12:00") { chloe_tomorrow }

  # --- a disagreement ----------------------------------------------------------------------------------------

  DISAGREED = [ "the coach answers", "staff leave it", "staff give it back", "the coach gives credit back", "the coach changes the credit", "the coach withdraws", "Ann books with the credit" ].freeze

  # Ann's lesson of yesterday, which was charged and which she disagrees about.
  def ann_disagrees
    @ann = student("Ann")
    booked(@ann, "2027-01-07 10:00")
    lesson = the_lesson
    travel_to t("2027-01-07 11:05")
    CardChargesJob.perform_now
    Disagreements::Write.new(lesson, user: @ann, side: "student", text: "We played for 20 minutes.", now: now).call
    decides = ->(choice) { -> { Disagreements::Decide.new(Disagreement.sole, choice: choice, decision: "Half was played.", by: User.find(@staff.id), now: now).call } }
    gives = ->(minutes) { -> { Waivers::Set.new(mia, Lesson.find(lesson.id), minutes: minutes, now: now).call } }
    { "the coach answers" => -> { Disagreements::Write.new(Lesson.find(lesson.id), user: mia.user, side: "coach", text: "We played it all.", now: now).call },
      "staff leave it" => decides.("unchanged"), "staff give it back" => decides.("refunded-60"),
      "the coach gives credit back" => gives.(60), "the coach changes the credit" => gives.(30),
      "the coach withdraws" => -> { Coach::Withdraw.new(mia, now: now).call },
      "Ann books with the credit" => -> { Requests::Book.new(ann, mia, times: [ t("2027-01-09 10:00") ], now: now).call } }
  end

  moments("a disagreement", happens: DISAGREED, at: "2027-01-05 09:00", now: "2027-01-08 09:00", ends: "2027-01-10 12:00") { ann_disagrees }

  # Mia gave Ann half an hour back for that lesson (given: before the bank was asked), and Ann's bank takes the S$80: the credit
  # goes with it, unless it was given after (M128).
  GIVEN = [ "the coach gives credit back", "the coach changes the credit", "her bank takes it back", "her bank gives it back", "Ann books with the credit", "staff give it back", "the hourly job" ].freeze

  def credit_and_her_bank(given: true, taken: false)
    acts = ann_disagrees
    intent = the_lesson.card_payments.sole.intent_id
    acts.fetch("the coach changes the credit").call if given
    says = ->(status) { @bank.dispute_becomes("dst_ann", intent_id: intent, stage: "CHARGEBACK", status: status, amount_cents: 8000) }
    hears = -> { Payments::Chargeback.new("dst_ann", now: now).call }
    says.("REQUIRES_RESPONSE")
    hears.call if taken
    says.("WON") if taken
    acts.merge("her bank takes it back" => hears, "her bank gives it back" => hears, "the hourly job" => -> { PackageCreditsJob.perform_now })
  end

  either_order("credit given back, and her bank", happens: GIVEN - [ "her bank gives it back" ], with: [ "her bank takes it back" ],
                                                  at: "2027-01-05 09:00", now: "2027-01-08 09:00", ends: "2027-01-10 12:00") { credit_and_her_bank }
  either_order("no credit given yet, and her bank", happens: GIVEN - [ "her bank gives it back", "Ann books with the credit" ], with: [ "her bank takes it back" ],
                                                    at: "2027-01-05 09:00", now: "2027-01-08 09:00", ends: "2027-01-10 12:00") { credit_and_her_bank(given: false) }
  either_order("credit given back, and her bank gives it back", happens: GIVEN - [ "her bank takes it back" ], with: [ "her bank gives it back" ],
                                                                at: "2027-01-05 09:00", now: "2027-01-08 09:00", ends: "2027-01-10 12:00") { credit_and_her_bank(taken: true) }

  # --- a disagreement, as an account closes or is switched off ---------------------------------------------------

  SHUT = [ "staff leave it", "staff decide for one side", "Ann closes her account", "Mia closes the account", "Ann's account is switched off", "Mia's account is switched off", "Mia is removed" ].freeze

  # Staff decide it three days after the lesson, when nothing else is outstanding for either of them.
  def decided_late(choice)
    decides = ->(picked) { -> { Disagreements::Decide.new(Disagreement.sole, choice: picked, decision: "Both of you wrote.", by: User.find(@staff.id), now: now).call } }
    closes = ->(id) { -> { Identity::CloseAccount.new(User.find(id), now: now).close!("CLOSE") } }
    switches = ->(id) { -> { Admin::AccountSwitches.off(User.find(id), reason: "Asked to", by: User.find(@staff.id), now: now) } }
    ann_id, mia_id = @ann.id, @mia.user_id
    @after = -> { left_by_closing(ann_id) }
    { "staff leave it" => decides.("unchanged"), "staff decide for one side" => decides.(choice),
      "Ann closes her account" => closes.(ann_id), "Mia closes the account" => closes.(mia_id),
      "Ann's account is switched off" => switches.(ann_id), "Mia's account is switched off" => switches.(mia_id),
      "Mia is removed" => -> { Admin::CoachRemovals.remove(mia, reason: "Asked to", by: User.find(@staff.id), now: now) } }
  end

  # Nobody closes an account with credit in it or a lesson still to be charged.
  def left_by_closing(ann_id)
    return [] unless Identity::Access.closed?(User.find(ann_id))

    [ ("Ann's account is closed with #{CreditBatch.all.sum(&:left_minutes)} minutes of credit" if CreditBatch.all.sum(&:left_minutes).positive?),
      ("Ann's account is closed with a lesson still to be charged" if Lesson.exists?(status: "confirmed")) ].compact
  end

  # Ann's lesson, charged to her card, and she disagrees.
  def charged_and_disagreed
    @ann = student("Ann")
    booked(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:05")
    CardChargesJob.perform_now
    Disagreements::Write.new(the_lesson, user: @ann, side: "student", text: "We played for 20 minutes.", now: now).call
    decided_late("refunded-60")
  end

  # The same, paid with an hour of credit she was given: that hour comes back.
  def paid_with_credit_and_disagreed
    @ann = student("Ann")
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, minutes: 60, source: "package", added_at: now, expires_on: Date.new(2027, 12, 1))
    booked(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 11:05")
    CardChargesJob.perform_now
    Disagreements::Write.new(the_lesson, user: @ann, side: "student", text: "We played for 20 minutes.", now: now).call
    decided_late("refunded-60")
  end

  # Mia said she wasn't there, and disagrees after all: staff can charge the lesson.
  def not_there_and_disagreed
    @ann = student("Ann")
    booked(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 10:30")
    NoShows::Report.new(@ann, the_lesson, now: now).call
    NoShows::Answer.new(the_lesson, agree: true, now: now, by: @mia.user).call
    travel_to t("2027-01-07 11:05")
    Disagreements::Write.new(the_lesson, user: @mia.user, side: "coach", text: "I was on court 3.", now: now).call
    decided_late("charged")
  end

  moments("a charged lesson, three days on", happens: SHUT, at: "2027-01-05 09:00", now: "2027-01-10 12:00", ends: "2027-01-13 12:00") { charged_and_disagreed }
  moments("a lesson paid with credit, three days on", happens: SHUT, at: "2027-01-05 09:00", now: "2027-01-10 12:00", ends: "2027-01-13 12:00") { paid_with_credit_and_disagreed }
  # --- a lesson link two people have open ----------------------------------------------------------------------

  LINK = [ "Ann confirms", "Ben confirms", "Ann declines", "the coach takes it back", "Ann picks another place", "the coach changes the place", "Mia accepts Cat's request", "Mia goes on holiday",
           "the holds job", "a new card", "Ann closes her account", "Ann's account is switched off", "Mia's account is switched off" ].freeze

  # A new student's link for Thu 7 Jan at 10 am, which leaves the place to whoever takes it: S$80, and S$10 or S$30 more for the
  # trip. Cat has asked for the same time. bank: Ann's bank has approved her payment for it (:held), or took the money (:taken),
  # which HiCoach has heard (:heard).
  def a_link(bank: nil)
    @ann, @ben, @cat = %w[Ann Ben Cat].map { student(_1) }
    ask(@cat, "2027-01-07 10:00")
    Places.finder = Places::Fake.new
    Trips.meter = trips = Trips::Fake.new(default: 7_200)
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    trips.distances[%w[ChIJhome00 ChIJfarrer02]] = 12_000
    @mia.update!(trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_tiers: [ { "km" => 5, "cents" => 1000 }, { "km" => 10, "cents" => 3000 } ])
    params = { student: { new: true }, starts_at: t("2027-01-07 10:00").iso8601, duration_minutes: 60, repeats: false, place_chosen_by: "student", court_booker: "student" }
    made = LessonLinks::Create.new(@mia, ActionController::Parameters.new(params), now: now).call
    link = -> { LessonLink.find(made.id) }
    theirs = made.first_lesson.id
    picks = ->(user, place) { LessonLinks::ChoosePlace.new(link.call, user, now: now, ticket: Places::Ticket.for(Places.suggest(place).first)).call }
    picks.(@ann, "kallang tennis")
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    if bank
      intent = Payments::Approval.new(Lesson.find(theirs), @ann, now: now).start.fetch(:intent_id)
      @bank.approve(intent)
      if bank != :held
        @bank.intent_becomes(intent, "SUCCEEDED")
        @bank.captured << [ intent, 9000 ]
      end
      Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call if bank == :heard
    end
    # Ann's page asks what her bank said before she can confirm.
    confirms = ->(user) { lambda do
      Payments::Approval.new(Lesson.find(theirs), ann, now: now).finish(intent) if bank && user == @ann
      LessonLinks::Confirm.new(link.call, User.find(user.id), now: now, learner_name: user.name, shown_cents: 9000).call
    end }
    off = ->(id) { -> { Admin::AccountSwitches.off(User.find(id), reason: "Asked to", by: User.find(@staff.id), now: now) } }
    farrer = Place.find_or_create_by!(google_place_id: "ChIJfarrer02") { _1.address = "Rutland Rd, Singapore" }
    { "Ann confirms" => confirms.(@ann), "Ben confirms" => confirms.(@ben),
      "Ann declines" => -> { LessonLinks::Decline.new(link.call, ann, now: now).call },
      "the coach takes it back" => -> { Lessons::CancelByCoach.new(mia, Lesson.find(theirs), reason: nil, scope: "this_lesson", now: now).call },
      "Ann picks another place" => -> { picks.(ann, "farrer") },
      "the coach changes the place" => lambda do
        there = ActionController::Parameters.new(location_name: "Farrer Park Tennis Centre", place_id: farrer.id, scope: "this_lesson")
        Lessons::EditDetails.new(mia, Lesson.find(theirs), there, now: now).call
      end,
      "the coach changes the place, not charging it" => lambda do
        there = { location_name: "Farrer Park Tennis Centre", place_id: farrer.id, scope: "this_lesson" }
        edit = ->(**more) { Lessons::EditDetails.new(mia, Lesson.find(theirs), ActionController::Parameters.new(**there, **more), now: now) }
        seen = edit.().place_charge[:seen]
        self.class.pause(0.1)
        edit.(charge_distance: false, shown: { place_charge: seen }).call
      end,
      "Mia accepts Cat's request" => -> { Requests::AcceptBooking.new(mia, Lesson.find_by!(payer: @cat), now: now).call },
      "Mia goes on holiday" => -> { Holidays::Set.new(mia, starts_on: Date.new(2027, 1, 7), ends_on: Date.new(2027, 1, 7), now: now).call },
      "the holds job" => -> { CardHoldsJob.perform_now },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) },
      "Ann closes her account" => -> { Identity::CloseAccount.new(ann, now: now).close!("CLOSE") },
      "Ann's account is switched off" => off.(@ann.id), "Mia's account is switched off" => off.(@mia.user_id),
      "Airwallex's message" => (-> { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call } if bank) }
  end

  CONFIRMS = [ "Ann confirms", "Ben confirms" ].freeze
  MOVED = [ "the coach changes the place", "the coach changes the place, not charging it" ].freeze
  ONLY_THE_REASON = "Ann's S$10 for the trip goes back to her card either way; only the reason staff read differs".freeze
  either_order("a link", happens: LINK, with: CONFIRMS, at: "2027-01-05 09:00", ends: "2027-01-07 13:00") { a_link }
  either_order("a link, and Ann's bank has approved", happens: LINK + [ "Airwallex's message" ], with: CONFIRMS + [ "Airwallex's message" ],
                                                      at: "2027-01-05 09:00", ends: "2027-01-07 13:00") { a_link(bank: :held) }
  either_order("a link, and Ann's bank took the money", happens: LINK + [ "Airwallex's message" ], with: CONFIRMS + [ "Airwallex's message" ],
                                                        at: "2027-01-05 09:00", ends: "2027-01-07 13:00",
                                                        but: { [ "Ben confirms", "Ann picks another place" ] => ONLY_THE_REASON,
                                                               [ "Ben confirms", "the coach changes the place" ] => ONLY_THE_REASON }) { a_link(bank: :taken) }
  # Only then does the coach choose whether anyone else pays the new place's distance charge (M242).
  either_order("a link, and HiCoach knows that Ann's bank took the money", happens: MOVED + CONFIRMS, with: MOVED,
                                                        at: "2027-01-05 09:00", ends: "2027-01-07 13:00",
                                                        but: { [ "the coach changes the place", "Ben confirms" ] => ONLY_THE_REASON }) { a_link(bank: :heard) }

  # --- a package link two people have open ---------------------------------------------------------------------------

  PACKAGE_LINK = [ "Ann buys", "Ben buys", "Ann's bank approves", "Ben's bank approves", "Airwallex's message", "Ann buys on another link", "the coach cancels the link", "the coach changes the price",
                   "the coach pauses the package", "the coach deletes the package", "the hourly job", "a new card", "Ann closes her account", "Ann's account is switched off", "Mia's account is switched off",
                   "Mia is removed" ].freeze

  # 2 hours for S$160, on a link anybody can buy through and one of Ann's own. Both have the bank's screen for the first open, and
  # their banks have just said yes.
  def a_package_link
    @ann, @ben = %w[Ann Ben].map { student(_1) }
    hours = package(2, 16_000)
    open_to_all, anns_own = Array.new(2) { PackageLink.create!(coach_profile: @mia, package: hours).id }
    buys = ->(user, link) { Packages::Buy.new(PackageLink.find(link), User.find(user.id), now: now, auto_renew: false, shown_cents: 16_000) }
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    anns, bens = [ @ann, @ben ].map { |user| buys.(user, open_to_all).start[:intent_id].tap { @bank.approve(_1) } }
    packages = -> { Coach::Packages.new(mia, now: now) }
    { "Ann buys" => -> { buys.(@ann, open_to_all).call }, "Ben buys" => -> { buys.(@ben, open_to_all).call },
      "Ann's bank approves" => -> { buys.(@ann, open_to_all).finish(anns) }, "Ben's bank approves" => -> { buys.(@ben, open_to_all).finish(bens) },
      "Airwallex's message" => -> { Packages::Buy.settle(PackagePurchase.find_by!(intent_id: anns), now: now) },
      "Ann buys on another link" => -> { buys.(@ann, anns_own).call },
      "the coach cancels the link" => -> { Coach::PackageLinks.new(mia, now: now).cancel!(open_to_all) },
      "the coach changes the price" => -> { packages.call.update!(hours.id, { price_cents: 15_000 }) },
      "the coach pauses the package" => -> { packages.call.update!(hours.id, { status: "paused" }) },
      "the coach deletes the package" => -> { packages.call.remove!(hours.id) },
      "the hourly job" => -> { PackageCreditsJob.perform_now },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) },
      "Ann closes her account" => -> { Identity::CloseAccount.new(ann, now: now).close!("CLOSE") },
      "Ann's account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "Mia's account is switched off" => -> { Admin::AccountSwitches.off(mia.user, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "Mia is removed" => -> { Admin::CoachRemovals.remove(mia, reason: "Asked to", by: User.find(@staff.id), now: now) } }
  end

  # What Ann's bank approved through the open link becomes what she bought through her own, and the open link is free again. Ben
  # is refused in the moment between ("can't be bought through this link any more"), and can press again; or he comes after it.
  ANN_MOVES_LINK = [ "Ben buys", "Ann's bank approves", "Ben's bank approves" ].to_h { [ [ _1, "Ann buys on another link" ], "the open link is hers for a moment" ] }.freeze
  either_order("a package link", happens: PACKAGE_LINK, with: PACKAGE_LINK.first(6), at: "2027-01-05 09:00", ends: "2027-01-07 13:00",
                                 but: ANN_MOVES_LINK) { a_package_link }

  # --- a package that renews, as its credit is used or paid back ----------------------------------------------------

  RENEWS = [ "the package renews", "the charging job", "the hourly job", "she cancels a lesson", "her bank takes the package back", "Mia is removed", "Mia's account is switched off", "staff make the credit last longer",
             "the coach changes the price", "the coach deletes the package", "a new card", "Ann asks for one lesson", "the coach says rain stopped it" ].freeze

  # Both her hours are booked: one for a lesson that has just ended, one for tomorrow.
  def a_package_used_up
    @ann = student("Ann")
    hours = package(2, 16_000)
    bought = buy(@ann, hours, renew: true)
    workers = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    booked(@ann, "2027-01-07 10:00")
    booked(@ann, "2027-01-08 10:00")
    ActiveJob::Base.queue_adapter = workers
    first, tomorrow = [ "2027-01-07 10:00", "2027-01-08 10:00" ].map { lesson(@ann, _1).id }
    @bank.dispute_becomes("dst_ann", intent_id: bought.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 16_000)
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    packages = -> { Coach::Packages.new(mia, now: now) }
    travel_to t("2027-01-07 11:00")
    { "the package renews" => -> { RenewPackageJob.perform_now(bought.id) },
      "the charging job" => -> { CardChargesJob.perform_now },
      "the hourly job" => -> { PackageCreditsJob.perform_now },
      "she cancels a lesson" => -> { Lessons::CancelByStudent.new(ann, Lesson.find(tomorrow), scope: "this_lesson", now: now).call },
      "her bank takes the package back" => -> { Payments::Chargeback.new("dst_ann", now: now).call },
      "Mia is removed" => -> { Admin::CoachRemovals.remove(mia, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "Mia's account is switched off" => -> { Admin::AccountSwitches.off(mia.user, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "staff make the credit last longer" => -> { Admin::ExtendCredit.call(CreditBatch.find_by!(package_purchase_id: bought.id), to: Date.new(2028, 1, 6), reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the coach changes the price" => -> { packages.call.update!(hours.id, { price_cents: 17_000 }) },
      "the coach deletes the package" => -> { packages.call.remove!(hours.id) },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) },
      "Ann asks for one lesson" => -> { ask(ann, "2027-01-08 14:00") },
      "the coach says rain stopped it" => -> { Weather::Report.new(mia, Lesson.find(first), stopped_at: t("2027-01-07 10:30"), now: now - 1).call } }
  end

  either_order("a package used up", happens: RENEWS, at: "2027-01-05 09:00", now: "2027-01-07 11:00", ends: "2027-01-08 17:00") { a_package_used_up }

  # --- staff change a lesson ----------------------------------------------------------------------------------------

  STAFF_CHANGE = [ "staff make it 2 hours", "staff make it half an hour", "staff move it", "staff move it far away", "the coach changes the place" ].freeze
  BESIDE_STAFF = [ "the holds job", "the charging job", "the student cancels", "the coach cancels", "the coach accepts a move", "a new card", "Airwallex's message", "credit is bought", "the account is switched off",
                   "the student closes the account", "Ann goes on holiday", "Mia goes on holiday" ].freeze

  # Ann's lesson of ann_with_a_lesson. minutes: of credit she had when she booked it. As the admin page does, staff send what it showed.
  def staff_change(start = "2027-01-07 10:00", minutes: 0)
    @ann = student("Ann")
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, minutes: minutes, source: "waiver", added_at: now, expires_on: Date.new(2027, 12, 1)) if minutes.positive?
    booked(@ann, start)
    later = t(start) + 4.hours
    asked = Reschedules::Ask.new(@ann, the_lesson, times: [ later ], now: now).call
    acts = lesson_acts
    Places.finder = Places::Fake.new
    Trips.meter = Trips::Fake.new(default: 12_000)
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    farrer = Place.create!(google_place_id: "ChIJfarrer02", address: "Rutland Rd, Singapore")
    tiers = [ { "km" => 5, "cents" => 1000 }, { "km" => 10, "cents" => 3000 } ]
    @mia.update!(trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_tiers: tiers)
    the_lesson.update_columns(surcharge_tiers: tiers)
    seen = Admin::ChangeLesson.shown(the_lesson)
    staff = ->(**change) { -> { Admin::ChangeLesson.call(the_lesson, by: User.find(@staff.id), now: now, reason: "Both asked", seen: seen, **change) } }
    day = t(start).to_date
    acts.merge(
      "the coach accepts a move" => -> { Reschedules::Answer.new(RescheduleRequest.find(asked.id), by: mia.user, accept: true, now: now, starts_at: later).call },
      "staff make it 2 hours" => staff.(minutes: 120), "staff make it half an hour" => staff.(minutes: 30), "staff move it" => staff.(starts_at: t(start) + 2.hours),
      "staff move it far away" => -> { staff.(place_ticket: Places::Ticket.for(Places.suggest("farrer").first)).call },
      "the coach changes the place" => lambda do
        there = ActionController::Parameters.new(location_name: "Farrer Park Tennis Centre", place_id: farrer.id, scope: "this_lesson")
        Lessons::EditDetails.new(mia, the_lesson, there, now: now).call
      end,
      "Ann goes on holiday" => -> { StudentHolidays::Set.new(ann, learners: [ own(ann) ], starts_on: day, ends_on: day, now: now).call },
      "Mia goes on holiday" => -> { Holidays::Set.new(mia, starts_on: day, ends_on: day, now: now).call }
    )
  end

  either_order("staff change it, two days before", happens: STAFF_CHANGE + BESIDE_STAFF, with: STAFF_CHANGE, at: "2027-01-05 09:00", ends: "2027-01-07 15:00") { staff_change }
  either_order("staff change it, an hour before", happens: STAFF_CHANGE + BESIDE_STAFF, with: STAFF_CHANGE, at: "2027-01-05 09:00", now: "2027-01-07 09:00", ends: "2027-01-07 15:00") { staff_change }
  either_order("staff change it, half paid with credit", happens: STAFF_CHANGE + BESIDE_STAFF, with: STAFF_CHANGE, at: "2027-01-05 09:00", ends: "2027-01-07 15:00") { staff_change(minutes: 30) }
  either_order("staff change it, as its card is held", happens: STAFF_CHANGE + BESIDE_STAFF - [ "Airwallex's message", "the charging job" ], with: STAFF_CHANGE,
                                                       at: "2027-01-05 09:00", now: "2027-01-07 10:00", ends: "2027-01-13 15:00") { staff_change("2027-01-13 10:00") }

  # --- another card, as the old one is asked ---------------------------------------------------------------------------

  CARD = [ "a new card", "another new card", "Airwallex ends her card" ].freeze
  ASKED = [ "the holds job", "the charging job", "Ann books", "Ann confirms a link", "Ann buys a package", "the package renews", "Ann pays what she owes", "Ann opens her bank's screen", "Ann joins a class" ].freeze

  # What asks Ann's card at 11 am on Thu 7 Jan: her lesson that ended just now, whose hold the bank dropped; the next, six days on;
  # and what she can press. declined: the old card says no from now on, and any other yes.
  def card_replaced(declined: false)
    @ann, @ben, @cat = %w[Ann Ben Cat].map { student(_1) }
    old = @ann.payment_cards.active.sole.consent_id
    booked(@ann, "2027-01-07 10:00")
    booked(@ann, "2027-01-13 10:00")
    ended = lesson(@ann, "2027-01-07 10:00")
    next_one = lesson(@ann, "2027-01-13 10:00")
    params = { student: { learner_id: own(@ann).id, payer_id: @ann.id }, starts_at: t("2027-01-09 10:00").iso8601, duration_minutes: 60, repeats: false, place_chosen_by: "coach",
               location_name: "Kallang Tennis Centre", court_booker: "coach" }
    made = LessonLinks::Create.new(@mia, ActionController::Parameters.new(params), now: now).call
    link = PackageLink.create!(coach_profile: @mia, package: package(2, 16_000))
    group = class_at("2027-01-10 10:00")
    setups = Array.new(2) { Payments::StartCard.new(@ann).call[:intent_id].tap { |setup| @bank.complete_setup(setup) } }
    travel_to t("2027-01-07 11:00")
    @bank.intent_becomes(ended.card_payments.last.intent_id, "CANCELLED")
    @bank.old_card = old if declined
    { "a new card" => -> { Student::CardPage.save(ann, intent_id: setups.first, now: now) },
      "another new card" => -> { Student::CardPage.save(ann, intent_id: setups.last, now: now) },
      "Airwallex ends her card" => lambda do
        @bank.disable_consent(old)
        PaymentCard.active.find_by(consent_id: old)&.update!(status: "disabled", replaced_at: now) # as Payments::Webhook#card_stopped
      end,
      "the holds job" => -> { CardHoldsJob.perform_now }, "the charging job" => -> { CardChargesJob.perform_now },
      "Ann books" => -> { ask(ann, "2027-01-11 10:00") },
      "Ann confirms a link" => -> { LessonLinks::Confirm.new(LessonLink.find(made.id), ann, now: now, shown_cents: 8000).call },
      "Ann buys a package" => -> { Packages::Buy.new(PackageLink.find(link.id), ann, now: now, auto_renew: false, shown_cents: 16_000).call },
      "Ann pays what she owes" => -> { Student::CardPage.pay(ann, now: now) },
      "Ann opens her bank's screen" => -> { Payments::Approval.new(Lesson.find(next_one.id), ann, now: now).start },
      "Ann joins a class" => -> { GroupClasses::Join.new(GroupClass.find(group.id), ann, now: now, myself: true).call } }
  end

  ASKED_HERE = (ASKED - [ "the package renews" ]).freeze
  either_order("another card", happens: CARD + ASKED_HERE, with: CARD, at: "2027-01-05 09:00", now: "2027-01-07 11:00", ends: "2027-01-13 12:00") { card_replaced }
  # "Once the lesson or class has started ... what isn't paid at the end is owed, and Pay now charges the new card" (spec, "Charging and credits").
  STAYS_OWED = CARD.first(2).to_h { [ [ _1, "the charging job" ], "declined on the old card, and owed until she pays with the new one" ] }.freeze
  either_order("another card, as the old one is declined", happens: CARD + ASKED_HERE, with: CARD, at: "2027-01-05 09:00", now: "2027-01-07 11:00", ends: "2027-01-13 12:00",
                                                           but: STAYS_OWED) { card_replaced(declined: true) }

  # --- the coach's wallet, as money goes back -----------------------------------------------------------------------------

  BACK = [ "staff give Dan's lesson back", "staff leave Dan's lesson", "Mia is removed", "Dan's bank takes it back", "the refunds job" ].freeze

  # money_to_pay_out, with Dan's lesson of Tue 5 Jan which he disagrees about.
  def money_goes_back
    @dan = student("Dan")
    booked(@dan, "2027-01-05 14:00")
    dans = lesson(@dan, "2027-01-05 14:00").id
    @before_payouts = lambda do
      Disagreements::Write.new(Lesson.find(dans), user: User.find(@dan.id), side: "student", text: "We played for 20 minutes.", now: now).call
    end
    acts = money_to_pay_out
    @bank.dispute_becomes("dst_dan", intent_id: Lesson.find(dans).card_payments.last.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    decides = ->(choice) { -> { Disagreements::Decide.new(Disagreement.sole, choice: choice, decision: "Half was played.", by: User.find(@staff.id), now: now).call } }
    acts.merge(
      "staff give Dan's lesson back" => decides.("refunded-60"), "staff leave Dan's lesson" => decides.("unchanged"),
      "Dan's bank takes it back" => -> { Payments::Chargeback.new("dst_dan", now: now).call },
      "Mia is removed" => -> { Admin::CoachRemovals.remove(mia, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the refunds job" => -> { CardRefundsJob.perform_now }
    )
  end

  either_order("the wallet, as money goes back", happens: WALLET + BACK, with: BACK, at: "2027-01-04 09:00", now: "2027-01-10 09:00", ends: "2027-01-10 12:00",
                                                but: { [ "staff give Dan's lesson back", "Dan's bank takes it back" ] => "his bank has the payment before the refund is sent, which then isn't (Payments::SendRefund)",
                                                       [ "a bank takes a package back", "Mia is removed" ] => "the same, for what Mia pays back of Eve's package" }) { money_goes_back }
  either_order("the coach's money, one or the other", happens: WALLET, at: "2027-01-04 09:00", now: "2027-01-10 09:00", ends: "2027-01-10 12:00") { money_to_pay_out }

  # --- a distance charge on its way back to the card ------------------------------------------------------------------------

  # What can happen to money that paid for nothing (LeftOverPayment). settles: as the admin panel's Unpaid page does.
  def left_over_acts(intent, dispute)
    { "the refunds job" => -> { CardRefundsJob.perform_now },
      "her bank takes it back" => -> { Payments::Chargeback.new(dispute, now: now).call },
      "Airwallex's message" => -> { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call },
      "staff press Settled" => lambda do
        left = LeftOverPayment.joins(:card_payment).find_by(card_payments: { intent_id: intent }) or raise Requests::Refused.new("none", "It isn't on the list")
        raise Requests::Refused.new("bank", "The bank is still deciding") if !left.settled? && left.why_not_settle
        raise Requests::Refused.new("back", "It goes back by itself") unless left.settle(by: User.find(@staff.id))
      end }
  end

  # Ann's bank took the S$90 for her lesson of Thu 7 Jan at once, S$10 of it for the trip. asked: her bank has asked about
  # it since. off: she has cancelled, and the job that sends the S$10 back hasn't run.
  def a_trip_paid_early(asked: false, off: false)
    @ann = student("Ann")
    @bank.asks_first << @ann.airwallex_customer_id
    booked(@ann, "2027-01-07 10:00")
    finish
    @bank.asks_first.clear
    the_lesson.update_columns(surcharge_cents: 1000, surcharge_km: 5)
    intent = Payments::Approval.new(the_lesson, ann, now: now).start.fetch(:intent_id)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 9000 ]
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    acts = lesson_acts
    @bank.dispute_becomes("dst_ann", intent_id: intent, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 9000)
    Payments::Chargeback.new("dst_ann", now: now).call if asked
    @bank.dispute_becomes("dst_ann", intent_id: intent, stage: "CHARGEBACK", status: "WON", amount_cents: 9000) if asked
    if off
      workers = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :test
      acts.fetch("the student cancels").call
      ActiveJob::Base.queue_adapter = workers
    end
    acts.merge(left_over_acts(intent, "dst_ann"), "her bank gives it back" => -> { Payments::Chargeback.new("dst_ann", now: now).call })
  end

  TRIP = [ "the student cancels", "the coach cancels", "the refunds job", "her bank takes it back", "staff press Settled", "Airwallex's message", "the holds job", "the charging job" ].freeze
  either_order("a trip paid early", happens: TRIP, at: "2027-01-05 09:00", ends: "2027-01-07 15:00") { a_trip_paid_early }
  either_order("a trip paid early, on its way back", happens: [ "the refunds job", "her bank takes it back", "staff press Settled", "Airwallex's message" ],
                                                     at: "2027-01-05 09:00", ends: "2027-01-07 15:00") { a_trip_paid_early(off: true) }
  either_order("a trip paid early, and her bank had asked", happens: [ "the student cancels", "the coach cancels", "the refunds job", "her bank gives it back", "staff press Settled" ],
                                                            at: "2027-01-05 09:00", ends: "2027-01-07 15:00") { a_trip_paid_early(asked: true) }

  # --- money taken for a place in a class, on its way back ----------------------------------------------------------------------

  PLACE_BACK = [ "Dan leaves", "the coach cancels the class", "the class job", "the refunds job", "his bank takes it back", "staff press Settled", "Airwallex's message", "Dan's account is switched off" ].freeze

  # Dan's bank took the S$60 for a place in class_with_a_place that was only to be held. left: Dan has given the place up since.
  def a_place_paid_early(left: false)
    @asks_again = true
    acts = class_with_a_place
    place = GroupClassPlace.find_by!(payer: @dan)
    place.card_payments.each { Payments::ReleaseHold.new(_1, now: now).call }
    intent = Payments::ClassApproval.new(place, User.find(@dan.id), now: now).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 6000 ]
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: now).call
    @bank.dispute_becomes("dst_dan", intent_id: intent, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 6000)
    acts.fetch("Dan leaves").call if left
    acts.merge(left_over_acts(intent, "dst_dan"), "his bank takes it back" => -> { Payments::Chargeback.new("dst_dan", now: now).call },
               "Dan's account is switched off" => -> { Admin::AccountSwitches.off(User.find(@dan.id), reason: "Asked to", by: User.find(@staff.id), now: now) })
  end

  either_order("a place paid early", happens: PLACE_BACK, at: "2027-01-05 09:00", ends: "2027-01-07 13:00") { a_place_paid_early }
  either_order("a place paid early, given up", happens: PLACE_BACK - [ "Dan leaves" ], with: [ "the class job", "the refunds job", "staff press Settled", "his bank takes it back" ],
                                               at: "2027-01-05 09:00", ends: "2027-01-07 13:00") { a_place_paid_early(left: true) }

  # Ann joined too, which made that class cheaper: it is over and cost Dan S$30, so S$30 of his S$60 goes back (M141), and his bank takes part of the S$60: what HiCoach
  # still holds pays first (M148). ended: the class job has run.
  def a_place_partly_taken(cents, ended:)
    @three_pay = 3000
    acts = a_place_paid_early
    acts.fetch("Ann joins").call
    travel_to t("2027-01-07 11:05")
    workers = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    ClassPaymentsJob.perform_now if ended
    ActiveJob::Base.queue_adapter = workers
    @bank.dispute_becomes("dst_dan", intent_id: CardPayment.where.not(taken_early_at: nil).sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: cents)
    acts
  end

  [ 2000, 3000 ].each do |cents|
    either_order("part of a place's money, S$#{cents / 100}", happens: [ "the class job", "the refunds job", "Airwallex's message", "his bank takes it back" ], with: [ "his bank takes it back" ],
                 at: "2027-01-05 09:00", now: "2027-01-07 11:06", ends: "2027-01-07 13:00") { a_place_partly_taken(cents, ended: false) }
    either_order("part of a place's money, S$#{cents / 100}, the class charged", happens: [ "the class job", "the refunds job", "Airwallex's message", "his bank takes it back" ], with: [ "his bank takes it back" ],
                 at: "2027-01-05 09:00", now: "2027-01-07 11:06", ends: "2027-01-07 13:00") { a_place_partly_taken(cents, ended: true) }
  end

  # --- an hour that had run out, as its lesson is called off -------------------------------------------------------------------

  RUN_OUT = [ "the coach cancels", "the student cancels", "the coach goes on holiday", "Ann goes on holiday", "the hourly job", "the holds job", "Ann asks for one lesson", "her bank takes the package back",
              "staff make the credit last longer", "Mia is removed", "the account is switched off" ].freeze
  AS_USED = [ "the coach cancels", "the coach says they weren't there", "the student cancels", "the charging job", "Ann asks for one lesson", "her bank takes the package back" ].freeze

  # Ann's 2 hours for S$160 last until Tue 2 Feb. One is booked for Mon 15 Feb at 10 am, and nobody booked the other.
  def an_hour_that_ran_out
    @ann = student("Ann")
    bought = buy(@ann, package(2, 16_000, weeks: 4), renew: false)
    travel_to t("2027-01-25 09:00")
    booked(@ann, "2027-02-15 10:00")
    late = the_lesson.id
    @bank.dispute_becomes("dst_ann", intent_id: bought.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 16_000)
    travel_to t("2027-02-04 09:00")
    PackageCreditsJob.perform_now
    lesson = -> { Lesson.find(late) }
    off = Date.new(2027, 2, 15)
    { "the coach cancels" => -> { Lessons::CancelByCoach.new(mia, lesson.call, reason: "other", scope: "this_lesson", now: now).call },
      "the student cancels" => -> { Lessons::CancelByStudent.new(ann, lesson.call, scope: "this_lesson", now: now).call },
      "the coach goes on holiday" => -> { Holidays::Set.new(mia, starts_on: off, ends_on: off, now: now).call },
      "Ann goes on holiday" => -> { StudentHolidays::Set.new(ann, learners: [ own(ann) ], starts_on: off, ends_on: off, now: now).call },
      "the hourly job" => -> { PackageCreditsJob.perform_now }, "the holds job" => -> { CardHoldsJob.perform_now }, "the charging job" => -> { CardChargesJob.perform_now },
      "Ann asks for one lesson" => -> { ask(ann, "2027-02-17 10:00") },
      "her bank takes the package back" => -> { Payments::Chargeback.new("dst_ann", now: now).call },
      "staff make the credit last longer" => -> { Admin::ExtendCredit.call(CreditBatch.find_by!(package_purchase_id: bought.id), to: Date.new(2027, 3, 31), reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the coach says they weren't there" => -> { NoShows::Answer.new(lesson.call, agree: true, now: now, by: mia.user).call },
      "Mia is removed" => -> { Admin::CoachRemovals.remove(mia, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) } }
  end

  either_order("an hour that had run out", happens: RUN_OUT, at: "2027-01-05 09:00", now: "2027-02-13 09:00", ends: "2027-02-17 13:00") { an_hour_that_ran_out }
  either_order("an hour that had run out, an hour before", happens: RUN_OUT, with: [ "the coach cancels", "the student cancels" ],
                                                           at: "2027-01-05 09:00", now: "2027-02-15 09:00", ends: "2027-02-17 13:00") { an_hour_that_ran_out }
  # She said at 10:30 that Mia wasn't there, and the lesson has just ended.
  either_order("an hour that had run out, as it is used", happens: AS_USED, at: "2027-01-05 09:00", now: "2027-02-15 11:00", ends: "2027-02-17 13:00") do
    an_hour_that_ran_out.tap do
      travel_to t("2027-02-15 10:30")
      NoShows::Report.new(ann, the_lesson, now: now).call
    end
  end

  # --- a class whose check never ran -------------------------------------------------------------------------------------------

  NEVER_CHECKED = [ "it was held", "it wasn't held", "the class job", "the small class check", "Airwallex's message", "a new card", "the account is switched off", "the coach says rain stopped it" ].freeze

  # Ann alone is in a class that needs 2, on Thu 7 Jan at 10 am. The jobs were off from the day before until it was over.
  def a_class_never_checked
    @ann = student("Ann")
    group = class_at("2027-01-07 10:00")
    join(group, @ann)
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    says = ->(held) { -> { GroupClasses::WasHeld.answer(GroupClass.find(group.id), held: held, by: User.find(@staff.id), now: now) } }
    { "it was held" => says.(true), "it wasn't held" => says.(false),
      "the class job" => -> { ClassPaymentsJob.perform_now }, "the small class check" => -> { CancelSmallClassesJob.perform_now },
      "Airwallex's message" => -> { Payments::Sync.new(GroupClassPlace.find_by!(payer: @ann).card_payments.last, now: now).call },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) },
      "the account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) },
      "the coach says rain stopped it" => -> { GroupClasses::WeatherStop.new(GroupClass.find(group.id), now: now).report(stopped_at: t("2027-01-07 10:30")) } }
  end

  either_order("a class never checked", happens: NEVER_CHECKED, with: NEVER_CHECKED.first(3), at: "2027-01-05 09:00", now: "2027-01-07 12:00", ends: "2027-01-08 13:00") { a_class_never_checked }

  # --- a charge whose answer was lost, for a lesson the coach then says they missed ------------------------------------------------

  LOST = [ "the coach says they weren't there", "the charging job", "the holds job", "Airwallex's message", "staff charge it after all", "staff press Settled", "her bank takes it back", "a new card" ].freeze

  # Ann's S$80 was taken as her lesson ended, HiCoach never heard, and her report of the last second came after. missed: Mia
  # has said so since.
  def an_answer_lost(missed: false)
    @ann = student("Ann")
    booked(@ann, "2027-01-07 10:00")
    acts = lesson_acts
    intent = the_lesson.card_payments.sole.intent_id
    @bank.dispute_becomes("dst_ann", intent_id: intent, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    travel_to t("2027-01-07 11:00")
    @bank.lose_answer = true
    CardChargesJob.perform_now
    @bank.lose_answer = false
    NoShows::Report.new(ann, the_lesson, now: now - 1).call
    says = -> { NoShows::Answer.new(the_lesson, agree: true, now: now, by: mia.user).call }
    says.call if missed
    acts.merge(left_over_acts(intent, "dst_ann"), "the coach says they weren't there" => says,
               "staff charge it after all" => lambda do
                 Disagreements::Write.new(the_lesson, user: mia.user, side: "coach", text: "I was on court 3.", now: now).call unless Disagreement.exists?
                 Disagreements::Decide.new(Disagreement.sole, choice: "charged", decision: "Mia was there.", by: User.find(@staff.id), now: now).call
               end)
  end

  either_order("a lost answer", happens: LOST - [ "staff charge it after all" ], at: "2027-01-05 09:00", now: "2027-01-07 11:05", ends: "2027-01-08 13:00") { an_answer_lost }
  either_order("a lost answer, and a coach who wasn't there", happens: LOST.drop(1), at: "2027-01-05 09:00", now: "2027-01-07 11:05", ends: "2027-01-08 13:00") { an_answer_lost(missed: true) }

  # --- a lesson without a card that goes ahead all the same ----------------------------------------------------------------------

  NO_CARD = [ "the holds job", "the charging job", "a new card", "the student cancels", "the coach cancels", "the coach accepts a move", "the account is switched off" ].freeze

  # Ann's card has stopped, and her lesson of Thu 14 Jan is still booked. imported: it came from the old app the evening before,
  # so it goes ahead and is paid at once.
  def ann_without_a_card(imported: false)
    @ann = student("Ann")
    booked(@ann, "2027-01-14 10:00")
    later = t("2027-01-14 14:00")
    asked = Reschedules::Ask.new(@ann, the_lesson, times: [ later ], now: now).call
    @ann.payment_cards.active.sole.then { |card| [ @bank.disable_consent(card.consent_id), card.update!(status: "disabled", replaced_at: now) ] }
    V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: the_lesson.id, booked_for: the_lesson.starts_at, created_at: t("2027-01-13 08:00")) if imported
    setup = Payments::StartCard.new(@ann).call[:intent_id]
    @bank.complete_setup(setup)
    { "the holds job" => -> { CardHoldsJob.perform_now }, "the charging job" => -> { CardChargesJob.perform_now },
      "a new card" => -> { Student::CardPage.save(ann, intent_id: setup, now: now) }, "pay now" => -> { Student::CardPage.pay(ann, now: now) },
      "the student cancels" => -> { Lessons::CancelByStudent.new(ann, the_lesson, scope: "this_lesson", now: now).call },
      "the coach cancels" => -> { Lessons::CancelByCoach.new(mia, the_lesson, reason: "other", scope: "this_lesson", now: now).call },
      "the coach accepts a move" => -> { Reschedules::Answer.new(RescheduleRequest.find(asked.id), by: mia.user, accept: true, now: now, starts_at: later).call },
      "the coach didn't turn up" => -> { NoShows::Report.new(ann, the_lesson, now: now - 1).call },
      "staff mark it paid to HiCoach" => lambda do
        owed = UnpaidCharge.find_by(lesson: the_lesson) or raise Requests::Refused.new("none", "Nothing is owed")
        Payments::Unpaid.mark_paid(owed, to: "hicoach", by: User.find(@staff.id), now: now)
      end,
      "the account is switched off" => -> { Admin::AccountSwitches.off(ann, reason: "Asked to", by: User.find(@staff.id), now: now) } }
  end

  either_order("moved from the old app without a card", happens: NO_CARD, at: "2027-01-05 09:00", now: "2027-01-13 20:00", ends: "2027-01-14 16:00") { ann_without_a_card(imported: true) }
  # The jobs were off from the day before until now.
  either_order("taught without a card", happens: [ "the holds job", "the charging job", "a new card", "pay now", "the coach didn't turn up", "staff mark it paid to HiCoach", "the account is switched off" ],
                                        at: "2027-01-05 09:00", now: "2027-01-14 11:00", ends: "2027-01-15 13:00",
                                        but: { [ "the charging job", "a new card" ] => "found without a card, and owed until she pays with the new one, as STAYS_OWED" }) { ann_without_a_card }

  # --- the bank takes what HiCoach refunded for its question ------------------------------------------------------------------------

  REFUNDED = [ "staff record the refund", "her bank takes S$40", "the coach withdraws", "the payouts job", "the refunds job", "staff give it back" ].freeze

  # Ann's S$80 lesson of Tue 5 Jan. Her bank asked about S$40 of it, HiCoach accepted, and staff made that refund at Airwallex.
  def refunded_for_her_bank
    @ann = student("Ann")
    booked(@ann, "2027-01-05 10:00")
    travel_to t("2027-01-05 11:00")
    CardChargesJob.perform_now
    Disagreements::Write.new(the_lesson, user: ann, side: "student", text: "We played for 20 minutes.", now: now).call
    travel_to t("2027-01-10 09:00")
    intent = the_lesson.card_payments.sole.intent_id
    @bank.dispute_becomes("dst_asked", intent_id: intent, stage: "RFI", status: "ACCEPTED", amount_cents: 4000)
    Payments::Chargeback.new("dst_asked", now: now).call
    @bank.refund_in_web_app(intent, 4000)
    @bank.dispute_becomes("dst_took", intent_id: intent, stage: "CHARGEBACK", status: "LOST", amount_cents: 4000)
    @after = lambda do
      off = -CoachEarning.where(lesson_id: the_lesson.id, source: %w[chargeback chargeback_returned]).sum(:amount_cents)
      dealt = CardDispute.sum(:refunded_cents).positive? || CardDispute.any?(&:money_taken?)
      off == (dealt ? 4000 : 0) || CardRefund.exists? ? [] : [ "S$40 went back to Ann for her bank, and S$#{off / 100} is off the coach" ]
    end
    { "staff record the refund" => lambda do
        asked = Payments::Chargeback.new("dst_asked", now: now)
        by = User.find(@staff.id)
        asked.record_refund(asked.refunds_to_record(by: by).map { _1.refund.id }, by: by)
      end,
      "her bank takes S$40" => -> { Payments::Chargeback.new("dst_took", now: now).call },
      "the coach withdraws" => -> { Coach::Withdraw.new(mia, now: now).call },
      "the payouts job" => -> { PayoutsJob.perform_now }, "the refunds job" => -> { CardRefundsJob.perform_now },
      "staff give it back" => -> { Disagreements::Decide.new(Disagreement.sole, choice: "refunded-30", decision: "Half was played.", by: User.find(@staff.id), now: now).call } }
  end

  either_order("refunded for her bank", happens: REFUNDED, with: REFUNDED.first(2), at: "2027-01-04 09:00", now: "2027-01-10 09:00", ends: "2027-01-10 12:00") { refunded_for_her_bank }

  moments("a coach who wasn't there, three days on", happens: SHUT, at: "2027-01-05 09:00", now: "2027-01-10 12:00", ends: "2027-01-13 12:00") { not_there_and_disagreed }

  private

  # Everything that is booked, paid, owed or given once it is all over, in words. Not the holds and tries that came to
  # nothing: how many there were is chance.
  def how_it_ended
    who = User.pluck(:id, :name).to_h
    who[nil] = "nobody"
    [ Lesson.all.filter_map do |l|
        # What closed one that costs nobody anything is chance too, when two things did.
        next if %w[declined expired].include?(l.status) || (l.status == "cancelled" && !l.cancellation.charged?)

        "lesson: #{who[l.payer_id]} #{l.starts_at.in_time_zone.strftime('%-d %b %H:%M')} #{l.duration_minutes} min #{l.status} #{l.cancellation&.reason} trip=#{l.surcharge_cents} credit=#{l.credit_uses.reject(&:returned?).sum(&:minutes)}"
      end,
      CardPayment.where.not(status: %w[failed released]).map { "card: #{who[_1.payer_id]} #{_1.status} #{_1.charged_cents || _1.amount_cents}" },
      PackagePurchase.packages.where(status: "paid").map { "package: #{who[_1.payer_id]} #{_1.charged_cents} back=#{_1.paid_back_cents} coach=#{_1.paid_out_cents}" },
      CreditBatch.includes(:credit_uses).map { "credit: #{who[_1.payer_id]} #{_1.source} #{_1.minutes} min, #{_1.left_minutes} left" },
      CoachEarning.all.map { "earned: #{_1.source} #{_1.amount_cents}" },
      UnpaidCharge.all.map { "owed: #{who[_1.payer_id]} #{_1.amount_cents} paid=#{_1.paid?} to=#{_1.paid_to} covered=#{_1.covered?}" },
      LeftOverPayment.all.map { "left over: #{_1.amount_cents} #{_1.why}" },
      CardRefund.all.map { "refund: #{_1.amount_cents} #{_1.status}" },
      CardDispute.all.map { "dispute: #{_1.amount_cents} #{_1.credit_minutes}" },
      Withdrawal.all.map { "withdrawal: #{_1.amount_cents} #{_1.status}" },
      Payout.where.not(status: "failed").map { "payout: #{_1.amount_cents} #{_1.status}" },
      PaymentCard.active.map { "saved card: #{who[_1.user_id]}" } ].flat_map(&:sort)
  end

  # What it has and lacks, beside each of the two.
  def differs(ended, in_turn)
    in_turn.map do |other, order|
      more, less = [ [ ended, other ], [ other, ended ] ].map { |a, b| a.tally.flat_map { |line, times| [ line ] * [ times - b.count(line), 0 ].max } }
      "  not as #{order}: #{[ *more.map { |line| "+ #{line}" }, *less.map { |line| "- #{line}" } ].join(' | ')}"
    end.join("\n")
  end

  # together: false does one after the other, in the order given. late: how many seconds either can start after the other.
  def try(at, happens_at, ends, pair, together: true, late: 0, &world)
    empty_the_database(but: [ Sport, Fee, RenewalSwitch ])
    travel_to t(at)
    @sides = []
    @after = @three_pay = @asks_again = nil
    @wrong_was = @wrong.size
    @errors.all.clear
    ActiveJob::Base.queue_adapter = Workers.new(self)
    Payments.gateway = @bank = FarBank.new
    @tennis = Sport.find_by!(name: "Tennis")
    @staff = User.create!(email: "ops@hicoach.app", name: "Ops")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
    @mia = coach("Mia Seah", "mia-seah")
    @ned = coach("Ned Ong", "ned-ong")
    acts = instance_exec(&world)
    finish
    travel_to t(happens_at)
    if together
      pair.shuffle.each do |name|
        side(name) do
          self.class.pause(late) if late.positive?
          acts.fetch(name).call
        end
      end
    else
      pair.each do |name|
        side(name, &acts.fetch(name))
        finish
      end
    end
    finish
    @wrong.concat(Array(@after&.call))
    # The clock goes on, as the jobs run: 5 and 20 minutes later, then once it is all over.
    [ 5.minutes, 20.minutes ].each { jobs(Time.current + _1) if Time.current + _1 < t(ends) }
    # And the day before a lesson, when its card must be held.
    [ 26.hours, 24.hours, 22.hours ].each { jobs(t(ends) - _1) if Time.current < t(ends) - _1 }
    [ 0, 5, 65 ].each { jobs(t(ends) + _1.minutes) }
    check
  end

  # Waits for both sides, and for whatever jobs they asked for.
  def finish
    while (thread = @sides.shift)
      thread.join(60) || (@wrong << "something waited a minute for a lock")
    end
    # What they wrote is read afresh: this thread answers a question it asked before from its cache.
    ActiveRecord::Base.connection.clear_query_cache
  end

  def jobs(clock)
    travel_to clock
    @bank.settle_transfers
    [ LapseRequestsJob, ExtendSeriesJob, ClassPaymentsJob, CardChargesJob, CardHoldsJob, PayoutsJob, CardRefundsJob, GiveClassPlacesJob, PackageCreditsJob ].each(&:perform_now)
    # As DisputesJob does each hour: what the bank took before a class was charged comes off once it is.
    CardDispute.pluck(:airwallex_id).each { Payments::Chargeback.new(_1, now: Time.current).call } if @asks_again
    finish
  end

  def check
    now = Time.current
    # Credit that reached a closed account is reported to staff every hour, as it should be.
    wrong = @errors.all.grep_v(/CloseAccount::CreditLeft/).map { "an error was reported: #{_1}" } + wrong_money + wrong_lessons(now) + wrong_credit + wrong_wallets(now) + wrong_notices + stuck(now) + twice_booked + wrong_weeks(now)
    @wrong.concat(wrong)
    @wrong << "(after: #{@told.keys.join('; ')})" if @wrong.size > @wrong_was
  end

  def now = Time.current

  # Booked and accepted, and its card held.
  def booked(user, start)
    ask(user, start)
    accept(user, start)
    lesson(user, start)
  end
end
