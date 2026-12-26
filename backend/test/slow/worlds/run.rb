# A made-up HiCoach that lives for weeks or months, day by day, to prove that no cent goes missing. How to run it, how long
# it takes and what it compares: README.md beside this file. Its name doesn't end in _test, so the normal run leaves it out.
#
#   ruby test/slow/worlds/run.rb usual 1
WORLDS = {
  "usual" => { DAYS: 21, START: "2027-01-18 00:00", COACHES: 3, STUDENTS: 30, STORM: 4, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "rain" => { RAIN: 1, DAYS: 21, START: "2027-01-18 00:00", COACHES: 3, STUDENTS: 30, STORM: 4, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "classes" => { CLASSES: 1, DAYS: 21, START: "2027-01-18 00:00", COACHES: 3, STUDENTS: 30, STORM: 2, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "meeting" => { MEET: 1, DAYS: 21, START: "2027-01-18 00:00", COACHES: 6, STUDENTS: 60, FR: 0.01, RARE: 0.1 },
  "jobs_off" => { JOBS_OFF: 1, DAYS: 21, START: "2027-01-18 00:00", COACHES: 3, STUDENTS: 30, STORM: 4, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "first_month" => { MOVE: 1, DAYS: 30, START: "2027-03-01 09:30", COACHES: 3, STUDENTS: 40, STORM: 2, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "year_end" => { YEAR2: 1, DAYS: 38, START: "2027-12-06 00:00", COACHES: 3, STUDENTS: 180, STORM: 2, BACK: 1, EDGE: 1, FR: 0.01 },
  "real_size" => { REAL: 1, DAYS: 7, START: "2027-01-18 00:00", COACHES: 58, STUDENTS: 1500, EDGE: 1, FR: 0.0005 },
  "whole_year" => { WHOLE_YEAR: 1, YEAR2: 1, DAYS: 420, START: "2027-01-04 00:00", COACHES: 3, STUDENTS: 18, EDGE: 1, FR: 0.005, RARE: 0.05, DISPUTED_FOR: 180 },
  "holidays" => { LATE_HOLIDAYS: 1, DAYS: 21, START: "2027-01-18 00:00", COACHES: 3, STUDENTS: 30, STORM: 2, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "landing" => { LANDING: 1, LATE_HOLIDAYS: 1, CARDS_STOPPED: 1, STOP_HOURS: 36, REFUND_FAILS: 0.4, DAYS: 21, START: "2027-01-18 00:00", COACHES: 4, STUDENTS: 40, STORM: 2, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "landing_classes" => { LANDING: 1, CLASSES: 1, EARLY: 1, CARDS_STOPPED: 1, STOP_HOURS: 36, REFUND_FAILS: 0.6, DAYS: 21, START: "2027-01-18 00:00", COACHES: 4, STUDENTS: 40, STORM: 2, BACK: 1, EDGE: 1, FR: 0.01, RARE: 0.1 },
  "rare_money" => { RARE_MONEY: 1, DAYS: 40, START: "2027-01-18 00:00", COACHES: 5, STUDENTS: 45, BACK: 1, EDGE: 1, FR: 0.01 },
  "old_screens" => { OLD_SCREENS: 1, CLASSES: 1, DAYS: 28, START: "2027-01-18 00:00", COACHES: 5, STUDENTS: 45, FR: 0.01 },
  "early_money" => { EARLY_MONEY: 1, OLD_SCREENS: 1, DAYS: 28, START: "2027-01-18 00:00", COACHES: 5, STUDENTS: 45, FR: 0.01 },
  "failing_database" => { DBF: 300, DAYS: 21, START: "2027-01-18 00:00", COACHES: 3, STUDENTS: 30, STORM: 4, BACK: 1, EDGE: 1, FR: 0.01 }
}.freeze
settings = WORLDS[ARGV[0]] or abort "Which world? #{WORLDS.keys.join(', ')}. Then a seed number."
{ CLOSE: 1, TAG: "-#{ARGV[0]}", SEED: ARGV[1] || 1 }.merge(settings).each { |name, value| ENV[name.to_s] ||= value.to_s }

require_relative "boot"
require_relative "bank"
require_relative "world"
require_relative "acts"
require_relative "oracle"

require_relative "dbfault" if ENV["DBF"]
class Sim
  include World, Acts, Oracle
  attr_reader :wrong, :counts

  def initialize(days:, coaches:, students:, start:, faults:)
    @r = R
    @days, @start, @faults = days, t(start), faults
    @scale = students / 100.0
    @counts, @tries = Hash.new(0), Hash.new(0)
    @wrong, @seen, @gone, @facts, @disputes, @approving, @held_messages = [], {}, {}, { late: {}, covered: {}, off: {}, lowered: {}, class_rain: {}, nobody_books: {}, by_hand: {}, won: {}, has_at: {} }, [], [], []
    @recipients, @classes, @taught_without_card, @credit_as_money, @bank_took_credit, @paid_early, @class_decided, @from_held = {}, {}, Set.new, Set.new, Set.new, {}, {}, {}
    @kept_money, @kept_decided = {}, Set.new
    @outage_ends = Time.at(0)
    out = ENV.fetch("OUT", "#{APP}/tmp/worlds")
    FileUtils.mkdir_p(out)
    @log = File.open("#{out}/seed-#{SEED}#{ENV['TAG']}.log", "w")
    travel_to @start
    fresh_database
    RenewalSwitch.create!(reason: "As on a server where staff turned it on", started_at: Time.utc(2026)) # packages renew by themselves
    build_world(coaches: coaches, students: students)
    @by_id = (@coaches.map(&:user) + @students + [ @staff ]).index_by(&:id)
    @coach_by_id = @coaches.index_by(&:id)
    drain
  end

  def admin_session
    s = ActionDispatch::Integration::Session.new(Rails.application)
    AdminSignIn.call(s, @staff)
    s
  end

  def run
    clock = @start
    @days.times do |d|
      day = @start.to_date + d
      # Moments of the day: every 20 minutes or so while people are up, every hour at night.
      stops = [ 1, 4 ].map { |h| day.in_time_zone + h.hours + 5.minutes } + (0...35).map { |i| day.in_time_zone + 6.hours + (i * 30 + @r.rand(25)).minutes }
      if ENV["EDGE"]
        m = day.in_time_zone
        stops = (stops + [ m, m + 30.seconds, m + 5.minutes, m + 40.minutes, m + 65.minutes, m + 23.hours + 40.minutes, m + 23.hours + 58.minutes, m + 1.day - 1.second ]).uniq.sort
      end
      stops.each do |at|
        next if at <= clock
        outages(at)
        if jobs_off?(at) then note("the jobs are off")
        elsif chance(0.01) then note("the jobs stop for a while")
        else
          run_jobs(clock, at)
          @last_jobs = at
        end
        travel_to at
        clock = at
        cards_stopped(at)
        @bank.settle(@r) if chance(0.2)
        deliver_messages unless @bank.down
        finish_approvals unless @bank.down
        acts_this_tick(1.0 / 32) if at.hour.between?(7, 22) || (ENV["EDGE"] && (at.hour == 23 || at.hour.zero?))
        sunday if at.sunday? && at.hour == 10 && !@bank.down
      end
      if ENV["YEAR2"] then year2_day(d)
      elsif d == @days * 2 / 3 && @coaches.size > 2 && !ENV["MOVE"] then remove_a_coach
      end
      @held_messages.shift(3).each { hook(_1) }
      check_all(full: (d % 14) == 13 || d == @days - 1)
      ActionMailer::Base.deliveries.clear
      @log.flush
      puts "seed #{SEED} day #{d + 1} #{day}: #{Lesson.count} lessons, #{@bank.captured.size} payments, #{@wrong.size} wrong" if d % 10 == 9 || d == @days - 1
      $stdout.flush
      break if ENV["STOP_AT"] && @wrong.size >= ENV["STOP_AT"].to_i
    end
    if ENV["CLOSE"] then require_relative "close"; close_books; audit_statements if ENV["YEAR2"] end
    report
  end

  # Every 3 days or so the server's jobs are off for a day, every second time from just before the 8 pm check of classes.
  # What was due then and is over by the end isn't made up for by itself.
  def jobs_off?(at)
    return false unless ENV["JOBS_OFF"]
    @off_from ||= (2..@days - 4).step(3).map { |d| (@start + d.days + (d.odd? ? 19.hours : 0) + @r.rand(d.odd? ? 55 : 24 * 60).minutes).then { |x| x..(x + (20 + @r.rand(16)).hours) } }
    off = @off_from.find { _1.cover?(at) }
    @outage_ends = [ @outage_ends, off.end + 1.hour ].max if off
    @jobs_off = !off.nil?
  end

  # CARDS_STOPPED=1: halfway, from 10 am to 10 pm (or for STOP_HOURS), staff close HiCoach and stop every card (Q29), then open it again. Nobody
  # is held or charged meanwhile, and what waited is taken up after. The evening's checks look again once that hour is over.
  def cards_stopped(at)
    return unless ENV["CARDS_STOPPED"]
    from, stop = @start + (@days / 2).days + 10.hours, ENV.fetch("STOP_HOURS", 12).to_i.hours
    if at >= from && @cards_off.nil?
      staff("close HiCoach and stop the cards") { Admin::Pauses.close!(staff: @staff, reason: "Sums are wrong", sign_in_shut: false, cards_stopped: true, let_in: "", now: now) }
      @cards_off = now..(from + stop)
      @outage_ends = [ @outage_ends, from + stop + 1.hour ].max
    elsif @cards_off && at >= @cards_off.end && Paused.on?
      made = CardPayment.where("created_at > ?", @cards_off.begin)
      # Not money taken before, which became credit meanwhile: no card is asked for that.
      packs = PackagePurchase.where("created_at > ?", @cards_off.begin).where(card_payment_id: nil)
      wrong!("#{made.count} card payments and #{packs.count} packages were begun while HiCoach was closed") if made.exists? || packs.exists?
      took = CardPayment.where(status: "charged", taken_early_at: nil).where("settled_at > ?", @cards_off.begin)
      waits = Lesson.where(status: "confirmed", ends_at: @cards_off.begin..now).count
      puts "CARDS stopped #{@cards_off.begin.in_time_zone} to #{now.in_time_zone}: #{waits} lessons that ended wait, #{took.count} charged meanwhile, #{Pause.count} on record"
      wrong!("charged while the cards were stopped: #{took.pluck(:intent_id, :status, :settled_at)}") if took.exists?
      staff("open HiCoach") { Admin::Pauses.open!(staff: @staff, now: now) }
    end
  end

  def outages(at)
    if @bank.down && at > @outage_ends
      @bank.down = false
      note("Airwallex is back")
    elsif @faults && !@bank.down && chance(0.0015)
      @bank.down = true
      @outage_ends = at + (20 + @r.rand(400)).minutes
      note("Airwallex is down until #{@outage_ends.in_time_zone}")
    end
    if @faults
      @bank.fault_rate = chance(0.03) ? 0.25 : ENV.fetch("FR", "0.002").to_f
      @outage_ends = [ @outage_ends, at + 25.minutes ].max if @bank.fault_rate > 0.1
    end
  end

  def report
    puts "=== seed #{SEED}: #{@days} days, #{Lesson.count} lessons (#{Lesson.where(status: "completed").count} taught), #{GroupClass.count} classes, #{PackagePurchase.where(status: 'paid').count} packages, #{@bank.captured.size} payments of #{@bank.captured.sum(&:last)}, #{@bank.refunds.size} refunds, #{@bank.payouts.size} transfers, #{@disputes.size} disputes, #{UnpaidCharge.count} unpaid, faults #{@bank.faults.values.sum}"
    taught = Lesson.where(status: "completed")
    by_card = taught.where(id: CardPayment.where(status: "charged").select(:lesson_id)).count
    by_credit = taught.where(id: CreditUse.where(status: "used").select(:lesson_id)).count
    puts "TAUGHT #{taught.count} of #{Lesson.count} lessons: #{by_card} charged to a card, #{by_credit} paid with credit#{'. HARDLY ANY: this run says little about charging a lesson at its end' if taught.count < Lesson.count / 5}"
    if defined?(DbFault)
      puts "DB #{DbFault::COUNT.map { |k, n| "#{k.join(' ')} #{n}" }.sort.join(', ')}"
      Risk::SEEN.sort_by { -_2 }.each { |place, n| puts "RISK #{n} x #{place}" }
      DbFault::PLACES.sort_by { -_2 }.each { |place, n| puts "SWALLOWED #{n} x #{place}" }
    end
    puts "FAULTS #{@bank.faults.sort_by { |k, _| k.map(&:to_s) }.map { |(n, w), c| "#{n} #{w} #{c}" }.join(", ")}"
    @wrong.each { |at, w| puts "#{at} #{w}" }
    File.write("#{File.dirname(@log.path)}/seed-#{SEED}#{ENV['TAG']}.counts", @counts.sort_by { |k, v| k }.map { |(a, b), n| "#{n}\t#{a}\t#{b}" }.join("\n"))
  end
end

require_relative "year2" if ENV["YEAR2"]
require_relative "meet" if ENV["MEET"]
require_relative "move" if ENV["MOVE"]
require_relative "real_size" if ENV["REAL"]
require_relative "holidays" if ENV["LATE_HOLIDAYS"]
require_relative "landing" if ENV["LANDING"]
require_relative "asks"
require_relative "whole_year" if ENV["WHOLE_YEAR"]
require_relative "rare_money" if ENV["RARE_MONEY"]
require_relative "old_screens" if ENV["OLD_SCREENS"]
require_relative "early_money" if ENV["EARLY_MONEY"]

module AdminSignIn
  def self.call(s, staff)
    s.host! "www.example.com"
    was = Identity::GoogleToken.method(:verify)
    Identity::GoogleToken.define_singleton_method(:verify) { |*| { uid: "g-ops", email: staff.email, name: staff.name, hd: "hicoach.app" } }
    s.post "/admin/sign_in/google", params: { credential: "token" }, as: :json
    raise "staff can't sign in: #{s.response.body[0, 300]}" unless s.response.status == 200
  ensure
    Identity::GoogleToken.define_singleton_method(:verify, was)
  end
end

world = Sim.new(days: ENV.fetch("DAYS", "183").to_i, coaches: ENV.fetch("COACHES", "10").to_i, students: ENV.fetch("STUDENTS", "100").to_i,
                start: ENV.fetch("START", "2027-01-04 00:00"), faults: ENV["FAULTS"] != "0")
world.run
exit 1 if world.wrong.any?
