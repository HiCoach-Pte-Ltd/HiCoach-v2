# The clock, the queue, the people and how they reach HiCoach.
class SimQueue
  def initialize = (@now, @later, @m = [], [], Mutex.new)
  def enqueue(job) = @m.synchronize { @now << job.serialize }
  def enqueue_at(job, at) = @m.synchronize { @later << [ at, job.serialize ] }
  def enqueue_after_transaction_commit? = true
  def stopping? = false
  def due
    @m.synchronize do
      d, @later = @later.partition { |at, _| at.to_f <= Time.current.to_f }
      out = @now + d.map(&:last)
      @now = []
      out
    end
  end
end

class SimErrors
  attr_reader :all
  def initialize = @all = []
  def report(error, handled:, severity:, context:, source: nil)
    return if error.is_a?(Payments::Unavailable) && error.message.match?(/sim|down/)
    return if defined?(DbFault) && DbFault.mine?(error)
    @all << [ Time.current.in_time_zone.strftime("%F %H:%M"), handled, "#{error.class}: #{error.message}", error.backtrace&.grep(/backend\/app/)&.first(3), context.except(:job).inspect[0, 200] ]
  end
end

module World
  include ActiveSupport::Testing::TimeHelpers
  FIRST = %w[Ava Ben Chloe Dan Ella Finn Gia Hugo Isla Jay Kira Leo Mia Noah Ola Pia Quinn Rae Sam Tia Uma Vic Wen Xin Yan Zoe].freeze

  def t(text) = Time.zone.parse(text)
  def chance(p) = @r.rand < p
  def pick(list) = list.empty? ? nil : list[@r.rand(list.size)]

  def build_world(coaches:, students:)
    Payments.gateway = @bank = SimBank.new(Random.new(SEED + 77))
    Places.finder = Places::Fake.new
    Trips.meter = @trips = Trips::Fake.new
    @trips.distances[%w[ChIJhome00 ChIJkallang01]] = 7200
    @trips.distances[%w[ChIJhome00 ChIJfarrer02]] = 12_300
    @trips.distances[%w[ChIJhome00 ChIJkallang03]] = 2_000
    ActiveJob::Base.queue_adapter = @queue = SimQueue.new
    Rails.error.subscribe(@errors = SimErrors.new)
    @tennis = Sport.create!(name: "Tennis")
    @squash = Sport.create!(name: "Squash")
    @staff = User.create!(email: "ops@hicoach.app", name: "Ops")
    StaffMember.create!(email: @staff.email, user: @staff, approves_payouts: true)
    @home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    @places = Places::Fake::PLACES.map { |id, (name, address, _)| Place.create!(google_place_id: id, address: "#{name}, #{address}") }
    @coaches = coaches.times.map { |i| make_coach(i) }
    @students = students.times.map { |i| make_student(i) }
    code("HICOACH20", kind: "percent", value: "20")
    code("HI150OFF", kind: "amount", value: "150", weekly: "limited", weeks: "2")
    code("FREE100", kind: "percent", value: "100")
  end

  def code(word, kind:, value:, weekly: "once", weeks: nil)
    PromoCode.create!(code: word, created_by: @staff, **(kind == "percent" ? { percent_off: value.to_i } : { amount_off_cents: value.to_i * 100 }), weekly_weeks: weeks&.to_i || 1)
  end

  RATES = [ 8000, 10_000, 8700, 13_000, 9550, 6000, 7500, 11_000, 8000, 15_000 ].freeze
  def make_coach(i)
    name = "Coach#{i} #{FIRST[i % 26]}"
    user = User.create!(email: "coach#{i}@example.sg", name: name, roles: %w[coach], password: "sim-password-1", password_confirmation: "sim-password-1")
    c = CoachProfile.create!(user: user, slug: "coach-#{i}", id_checked_at: Time.current, cancellation_window_hours: [ 24, 12, 48, 24, 6 ][i % 5], weather_step_minutes: [ 15, 20, 30, 60, 0 ][i % 5],
                             surcharge_when_no_trip: i.odd?)
    c.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 }, { "km" => 10, "cents" => 4000 } ], trips_start_from: "1 Home Rd", trips_start_place: @home) if i % 3 == 0
    CoachSport.create!(coach_profile: c, sport: @tennis, hourly_rate_cents: RATES[i % 10])
    CoachSport.create!(coach_profile: c, sport: @squash, hourly_rate_cents: RATES[(i + 3) % 10]) if i % 4 == 0
    (1..7).each { WeeklyAvailability.create!(coach_profile: c, weekday: _1, start_minute: 7 * 60, end_minute: 22 * 60) }
    Coach::SaveBankAccount.new(c, bank: "dbs", account_number: format("00123%05d", i), account_name: name, now: Time.current).call
    rate = RATES[i % 10]
    [ [ 10, "per_lesson" ], [ 5, "upfront" ], [ 3, "per_lesson" ], [ 2, "upfront" ] ].each_with_index do |(h, how), k|
      Package.create!(coach_profile: c, sport: k == 3 && i % 4 == 0 ? @squash : @tennis, hours: h, price_cents: (rate * h * 0.93 / 100).round * 100 + (k * 13), payout: how, expiry_weeks: ENV["BACK"] ? 4 : (k == 2 ? 4 : 26))
    end
    PromoCode.create!(coach_profile: c, code: "COACH#{i}X", percent_off: [ 10, 33, 15, 50, 100 ][i % 5], packages: i.even?, weekly_weeks: [ 1, 3, nil ][i % 3])
    PromoCode.create!(coach_profile: c, code: "FLAT#{i}X", amount_off_cents: [ 1500, 7950, 9000 ][i % 3], weekly_weeks: 1)
    c
  end

  def make_student(i)
    user = User.create!(email: "student#{i}@example.sg", name: "#{FIRST[i % 26]}#{i} Tan", roles: [ i % 3 == 0 ? "parent" : "student" ], password: "sim-password-1", password_confirmation: "sim-password-1")
    if i % 9 == 3 # the other parent of the child before them, with a card and credit of their own
      GuardianLink.create!(parent: user, learner: Learner.find_by!(name: "Kid#{i - 3} Tan"))
    elsif i % 3 == 0
      kid = Learner.create!(name: "Kid#{i} Tan", birth_year: 2015)
      GuardianLink.create!(parent: user, learner: kid)
    else
      Learner.create!(name: user.name, user: user)
    end
    user
  end

  def learner(user)
    Learner.find_by(user: user) || GuardianLink.where(parent_id: user.id).order(:created_at, :id).first&.learner
  end

  # --- reaching HiCoach -----------------------------------------------------------------------------
  Answer = Struct.new(:status, :body) do
    def ok? = status.between?(200, 299)
    def code = body.is_a?(Hash) ? body.dig("error", "code") : nil
    def [](k) = body.is_a?(Hash) ? body[k] : nil
  end

  def session(user)
    (Thread.current[:sessions] ||= {})[user.id] ||= ActionDispatch::Integration::Session.new(Rails.application).tap { _1.host!("www.example.com") }
  end

  # The app gets "something went wrong" when the database fails (tests raise it instead).
  def call(verb, user, path, params = nil, note: nil)
    call!(verb, user, path, params, note: note)
  rescue ActiveRecord::ActiveRecordError => e
    raise unless defined?(DbFault) && DbFault.mine?(e)
    Answer.new(500, { "error" => { "code" => "database_failed" } }).tap { log(user, "#{verb} #{path}", _1) }
  end

  def password_of(_user) = "sim-password-1"

  def call!(verb, user, path, params = nil, note: nil)
    Thread.current[:db_hit] = false
    s = session(user)
    token = (@tokens ||= {})[user.id]
    unless token
      s.post "/api/v1/sessions", params: { email: user.email, password: password_of(user) }, as: :json
      token = @tokens[user.id] = JSON.parse(s.response.body)["token"]
    end
    headers = { "Authorization" => "Bearer #{token}", "Accept" => "application/json" }
    if verb == :get then s.get("/api/v1/#{path}", params: params, headers: headers)
    else s.public_send(verb, "/api/v1/#{path}", params: params || {}, headers: headers, as: :json)
    end
    if s.response.status == 401 && !@retrying && Identity::Access.refused?(User.find(user.id)) == false
      @tokens.delete(user.id)
      @retrying = true
      return call(verb, user, path, params, note: note).tap { @retrying = false }
    end
    a = Answer.new(s.response.status, (JSON.parse(s.response.body) rescue s.response.body.to_s[0, 300]))
    log(user, "#{verb} #{path} #{params&.to_json&.slice(0, 300)} #{note}", a) unless verb == :get
    if a.status >= 500 && a.code.nil? && !Thread.current[:db_hit]
      wrong!("a #{a.status} for #{verb} #{path} #{params.inspect[0, 200]}: #{a.body.to_s[0, 300]}")
    end
    a
  end

  def log(who, what, a)
    key = "#{what[/\A\w+ [a-z_]+/]} #{what.gsub(/\h{8}-\h{4}-\S+/, 'ID')[/\S+ (\S+)/, 1].to_s.gsub(/coach-\d+/, 'C').gsub(/(package_links|lesson_links|group_classes)\/[^\/]+/, '\1/X')}"
    @counts[[ key, a.ok? ? "ok" : (a.code || a.status).to_s ]] += 1
    @log.puts "#{Time.current.in_time_zone.strftime('%F %H:%M')} #{who.name} | #{what} => #{a.status} #{a.code}"
  end

  def note(what) = @log.puts("#{Time.current.in_time_zone.strftime('%F %H:%M')} ** #{what}")

  # What staff do goes through the services the admin pages call.
  def staff(what)
    r = yield
    @counts[[ "staff #{what}", "ok" ]] += 1
    note("staff: #{what}")
    r
  rescue Admin::Refused, Requests::Refused, Payments::Unavailable => e
    @counts[[ "staff #{what}", e.is_a?(Payments::Unavailable) ? "unavailable" : e.message[0, 60] ]] += 1
    note("staff refused: #{what}: #{e.message}")
    nil
  rescue ActiveRecord::ActiveRecordError => e
    raise unless defined?(DbFault) && DbFault.mine?(e)

    note("staff #{what}: the database failed") # They read an error page, and can press again.
  end

  def drain
    return if @jobs_off
    20.times do
      jobs = @queue.due
      break if jobs.empty?
      jobs.each { |j| run_job(j["job_class"]) { ActiveJob::Base.execute(j) } }
    end
  end

  def run_job(name)
    defined?(DbFault) ? DbFault.in_job { yield } : yield
  rescue Payments::Unavailable
    @counts[[ "job #{name}", "unavailable" ]] += 1
  rescue StandardError => e
    @counts[[ "job #{name}", e.class.name ]] += 1
    return if defined?(DbFault) && DbFault.mine?(e)
    wrong!("the job #{name} failed: #{e.class}: #{e.message[0, 300]} #{e.backtrace.grep(/backend\/app/).first(3)}")
  end

  # Jobs due between two moments, each at its own minute.
  SKIP = %w[lost_jobs clear_failed_jobs clear_solid_queue_finished_jobs refresh_rain calendar_busy_times clear_disagreement_files trip_start_positions clear_place_positions clear_email_codes clear_ended_sign_ins lost_jobs day_hours].freeze
  def run_jobs(from, to)
    @tasks ||= YAML.load_file("#{APP}/config/recurring.yml").fetch("production").except(*SKIP).map { |n, task| [ n, task, Fugit.parse(task["schedule"]) ] }
    due = @tasks.filter_map do |n, task, cron|
      last = cron.previous_time(EtOrbi::EoTime.new(to.to_f + 1, "Asia/Singapore")).to_f
      [ last, n, task ] if last > from.to_f
    end
    due.sort_by { [ _1[0], _1[1] ] }.each do |at, n, task|
      travel_to Time.zone.at(at)
      run_job(task["class"] || n) { task["class"] ? task["class"].constantize.perform_now : eval(task["command"]) }
      drain
    end
    travel_to to
  end

  # What Airwallex tells HiCoach: twice, late, out of order, or never.
  def deliver_messages
    @held_back ||= []
    new = @bank.messages.slice!(0..)
    all = new + @held_back
    @held_back = []
    all.shuffle(random: @r).each do |m|
      x = @r.rand
      if x < 0.12 then @held_back << m; next
      elsif x < (ENV["SILENT"] ? 0.5 : 0.18) && (ENV["DROP_DISPUTES"] || !m[:name].start_with?("payment_dispute")) then next
      end
      hook(m)
      hook(m) if chance(0.15)
      @held_back << m if chance(0.03)
    end
  end

  def hook(m)
    @hooks ||= ActionDispatch::Integration::Session.new(Rails.application)
    body, stamp = m.to_json, (Time.current.to_f * 1000).to_i.to_s
Thread.current[:db_hit] = false
    begin
      @hooks.post "/webhooks/airwallex", params: body, headers: { "CONTENT_TYPE" => "application/json", "x-timestamp" => stamp, "x-signature" => OpenSSL::HMAC.hexdigest("SHA256", Payments::Webhook.secret, stamp + body) }
    rescue ActiveRecord::ActiveRecordError => e
      raise unless defined?(DbFault) && DbFault.mine?(e)
      return (@held_back ||= []) << m
    end
    @counts[[ "webhook #{m[:name]}", @hooks.response.status.to_s ]] += 1
    (@held_back ||= []) << m if @hooks.response.status >= 500 && (@again ||= {}.compare_by_identity)[m].to_i < 60 && (@again[m] = @again[m].to_i + 1) # Airwallex sends it again, for about 3 days (once wasn't enough: 934U)
    wrong!("webhook #{m} answered #{@hooks.response.status}") if @hooks.response.status == 500 && !Thread.current[:db_hit]
    drain
  end

  def wrong!(what)
    key = what.gsub(/\h{8}-\h{4}-\h{4}-\h{4}-\h{12}/, "ID")
    return if @seen[key]
    @seen[key] = true
    @wrong << [ Time.current.in_time_zone.strftime("%F %H:%M"), what ]
    @log.puts "!!!! #{Time.current.in_time_zone.strftime('%F %H:%M')} #{what}"
  end
end
