# What people read, against what happened: every page, API answer, notice and email about a lesson, after each step.
module WordsRead
  MONEY = /S\$|charg|credit|\bheld|\bhold|\bpaid?\b|\bpays\b|\bfree\b|refund|went back|goes back|comes back|\bowe/i
  Seen = Struct.new(:count, :example)

  def catalog = @@catalog ||= {}

  def open_readers
    @push = Push.current = Push::Fake.new
    @mails = ActionMailer::Base.deliveries.size
    @renewal_said, @home_earn, @coach_said, @told, @around, @rounds, @staff_said, @staff_session, @staff_again, @plain, @noted, @decided = nil
    @digests, @claims, @last_pages = {}, {}, {}
    @readers = {}
    @people.each { |u| u.update!(password: "correct-horse", whatsapp_number: "+6591230#{100 + @people.index(u)}") }
    @mia.user.update!(password: "correct-horse")
    @people.each { give_phone(_1, exp: 400.days.from_now) }
    give_phone(@mia.user, exp: 400.days.from_now)
    if @dan
      @dan.update!(password: "correct-horse", whatsapp_number: "+6591230999")
      give_phone(@dan, exp: 400.days.from_now)
    end
    @browser, @api = {}, {}
  end

  def reader(user)
    @browser[user.id] ||= open_session.tap do |s|
      s.post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" }
      raise "no sign-in for #{user.name}: #{s.response.status}" unless s.response.redirect?
    end
  end

  def token(user)
    was = @api[user.id]
    return was[1] if was && was[0] > now - 10.days

    s = (@plain ||= open_session)
    s.post "/api/v1/sessions", params: { email: user.email, password: "correct-horse" }, as: :json
    (@api[user.id] = [ now, s.response.parsed_body.fetch("token") ])[1]
  end

  def web(user, path)
    s = reader(user)
    s.get path
    if s.response.redirect? && s.response.location.include?("sign") || s.response.status == 401
      @browser.delete(user.id)
      (s = reader(user)).get path
    end
    return [] if [ 302, 404 ].include?(s.response.status)
    wrong("a page fails", "#{user.name} #{path}: #{s.response.status}") unless s.response.status == 200

    html_words(s.response.body)
  end

  def html_words(body)
    doc = Nokogiri::HTML(body)
    doc.css("script,style,template,head,nav").remove
    doc.css("br").each { _1.replace("\n") }
    doc.css("tr").map { |tr| tr.css("th,td").map { _1.text.squish }.join(": ") }.then do |rows|
      doc.css("table").remove
      dls = doc.css("dl").flat_map { |dl| dl.css("dt").map { |dt| "#{dt.text.squish}: #{dt.xpath('following-sibling::dd[1]').text.squish}" } }
      doc.css("dl").remove
      doc.css("p,li,h1,h2,h3,h4,div,section,summary,button,a").each { _1.add_child("\n") ; _1.add_previous_sibling("\n") }
      rows + dls + doc.text.split("\n").map(&:squish)
    end.reject(&:empty?).uniq
  end

  def api(user, path)
    s = (@plain ||= open_session)
    s.get path, headers: { "Authorization" => "Bearer #{token(user)}" }
    return [ nil, [] ] if s.response.status == 404
    wrong("an API answer fails", "#{user.name} #{path}: #{s.response.status} #{s.response.body[0, 200]}") unless s.response.status == 200

    data = s.response.parsed_body
    [ data, strings(data) ]
  end

  def strings(data, key = nil)
    case data
    when Hash then data.flat_map { |k, v| k == "label" && data.key?("value") ? [ "#{v}: #{data['value']}" ] : strings(v, k) }
    when Array then data.flat_map { strings(_1, key) }
    when String then [ data.squish ]
    else []
    end.uniq
  end

  def staff_page(path)
    unless @staff_session
      @staff_session = open_session
      Identity::GoogleToken.stub(:verify, { uid: "g-ops", email: @staff.email, name: "Ops", hd: "hicoach.app" }) { @staff_session.post "/admin/sign_in/google", params: { credential: "token" }, as: :json }
    end
    @staff_session.get path
    if @staff_session.response.status != 200
      @staff_session = nil
      return staff_page(path) unless @staff_again.tap { @staff_again = true }
      wrong("a page fails", "staff #{path}")
    end
    html_words(@staff_session.response.body)
  end

  # --- the facts --------------------------------------------------------------------------------------------------

  Facts = Struct.new(:status, :held, :taken, :back_done, :back_going, :owed, :reserved, :used, :given, :returned, :stage, :reason, keyword_init: true)

  def facts(l)
    ids = l.card_payments.map(&:intent_id).compact
    held = @bank.held.select { ids.include?(_1.first) }.map(&:last)
    taken = @bank.captured.select { ids.include?(_1.first) }.sum(&:last) + @bank.early.slice(*ids).values.sum
    backs = @bank.refunds.values.select { ids.include?(_1[:intent_id]) }
    uses = l.credit_uses.to_a
    Facts.new(status: l.status, held: held, taken: taken, back_done: backs.select { %w[SETTLED ACCEPTED].include?(_1[:state]) }.sum { _1[:amount_cents] },
              back_going: backs.select { _1[:state] == "RECEIVED" }.sum { _1[:amount_cents] },
              owed: (l.unpaid_charge && !l.unpaid_charge.paid? ? l.unpaid_charge.amount_cents : 0),
              reserved: uses.select(&:reserved?).sum(&:minutes), used: uses.select { _1.status == "used" }.sum(&:minutes),
              returned: uses.select(&:returned?).sum(&:minutes), given: CreditBatch.where(lesson_id: l.id).sum(:minutes),
              stage: stage(l), reason: l.cancellation&.reason)
  end

  def stage(l)
    if now < l.starts_at - 6.days then "far"
    elsif now < l.starts_at - 48.hours then "week"
    elsif now < l.starts_at - 24.hours then "2d"
    elsif now < l.starts_at then "soon"
    elsif now < l.ends_at then "on"
    elsif now < l.ends_at + 6.minutes then "just over"
    else "over"
    end
  end

  def digest(l, f) = [ f.to_a, l.attributes.except("updated_at", "created_at"), l.weather_report&.id, l.student_weather_report&.status, l.no_show_report&.status, l.disagreement&.attributes&.values_at("outcome", "decided_at"), l.unpaid_charge&.attributes&.values_at("paid_to", "covered_at", "paid_at"), l.card_payments.map(&:status).sort ].hash

  def cents(text) = (text.delete(",").to_r * 100).to_i
  def amounts(line, re) = line.scan(re).flatten.compact.map { cents(_1) }
  A = 'S\$([\d,]+(?:\.\d\d)?)'

  def note(who, line, l, f)
    return unless line.match?(MONEY)

    shape = line.gsub(/S\$[\d,.]*\d/, "S$#").gsub(/\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \d+ \w{3}( \d{4})?/, "DAY").gsub(/\d+:\d\d [ap]m/, "TIME").gsub(/\d+(\.\d+)?/, "#").gsub(/Ann|Ben|Kit/, "NAME")
    key = [ who, shape ]
    seen = catalog[key] ||= Seen.new(0, "#{line} || #{f.to_h.map { |k, v| "#{k}=#{v}" }.join(' ')}")
    seen.count += 1
  end

  # --- after each step ---------------------------------------------------------------------------------------------

  def read_all
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    read_all_now
    (@@time ||= Hash.new(0))[:lessons] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - began
  end

  def read_all_now
    lessons = mine.includes(:learner, :payer, :cancellation, :unpaid_charge, :credit_uses, :card_payments, :disagreement, :weather_report, :no_show_report).order(:starts_at).to_a
    read_told(lessons)
    coach_said
    return if @bank.down

    lessons.each do |l|
      f = facts(l)
      d = digest(l, f)
      next if @digests[l.id] == d

      @digests[l.id] = d
      read_lesson(l, f)
    end
  end

  # Only the time moved on: the two pages that say most about it are enough.
  def read_lesson(l, f)
    payer = l.payer
    only_time = (@money_was ||= {})[l.id] == (money = f.to_a.values_at(0, 1, 2, 3, 4, 5, 6, 7, 8, 9)) && %w[far week 2d].include?(f.stage)
    @money_was[l.id] = money
    pages = only_time ? { "app payer" => api(payer, "/api/v1/student/lessons/#{l.id}").last, "coach" => api(@mia.user, "/api/v1/coach/lessons/#{l.id}").last } : { "web payer" => web(payer, "/home/lessons/#{l.id}"), "app payer" => api(payer, "/api/v1/student/lessons/#{l.id}").last,
              "coach" => api(@mia.user, "/api/v1/coach/lessons/#{l.id}").last, "staff" => staff_page("/admin/lessons/#{l.id}") }
    if !only_time && @dan && l.learner_id == @kit.id
      other = payer == @dan ? @people[1] : @dan
      pages["web other"] = web(other, "/home/lessons/#{l.id}")
      pages["app other"] = api(other, "/api/v1/student/lessons/#{l.id}").last
    end
    pages.each { |who, lines| sums(who, lines, l, f) }
    pages.each { |who, lines| lines.each { |line| note(who, line, l, f); true_now(who, line, l, f) } }
    same_words(pages["web payer"], pages["app payer"], l, "payer") if pages["web payer"]
    same_words(pages["web other"], pages["app other"], l, "other") if pages["web other"]
    forecasts(pages, l, f)
    said_before(l, f)
    @last_pages[l.id] = pages
  end

  def lie(who, line, l, f, why) = wrong("#{who} reads something untrue: #{why}", "#{title(l)} [#{who}] \"#{line}\" but #{f.to_h.compact.map { |k, v| "#{k}=#{v}" }.join(' ')}", "#{who} #{why} #{line}")

  # What each sentence claims now.
  def true_now(who, line, l, f)
    dup = line.dup
    amounts(dup, /#{A} (?:is )?held on/).each { lie(who, line, l, f, "held") unless f.held.include?(_1) }
    amounts(dup, /#{A} charged to/).each { lie(who, line, l, f, "charged") unless f.taken == _1 }
    amounts(dup, /#{A} went back/).each { lie(who, line, l, f, "went back") unless f.back_done == _1 }
    amounts(dup, /#{A} is going back/).each { lie(who, line, l, f, "is going back") unless f.back_done + f.back_going == _1 }
    amounts(dup, /#{A} not paid yet/).each { lie(who, line, l, f, "owed") unless f.owed == _1 }
    if %w[cancelled declined].include?(f.status) && dup.match?(/nothing (?:is |was )?charged|isn't charged/i) && !dup.start_with?("It isn't charged if")
      lie(who, line, l, f, "nothing charged") if f.taken - f.back_done - f.back_going > 0 && !dup.match?(/came back|credit/)
    end
    if who.start_with?("lessons/history") && (cost = dup[/\A(?:Cancelled, )?#{A}/, 1])
      lie(who, line, l, f, "what it cost") unless [ f.taken, f.owed, l.unpaid_charge&.amount_cents ].include?(cents(cost))
      lie(who, line, l, f, "what came back") if (back = dup[/#{A} back/, 1]) && cents(back) != f.back_done + f.back_going
    end
    @earn_said = [ l.id, cents($1) ] if who == "coach home" && dup =~ /You earn #{A}/ && (@home_earn ||= {})[l.id] = [ cents($1), now, f.reserved, l.duration_minutes, l.rate_cents ]
    if who == "staff"
      amounts(dup, /\AHeld on the card: #{A}/).each { lie(who, line, l, f, "held") unless f.held.include?(_1) }
      amounts(dup, /\ACharged to the card: #{A}/).each { lie(who, line, l, f, "charged") unless f.taken == _1 }
      amounts(dup, /\AOwed: #{A}/).each { lie(who, line, l, f, "owed") unless f.owed == _1 }
      lie(who, line, l, f, "credit held") if dup.start_with?("Credit held: ") && f.reserved.zero?
    end
    minutes_claims(who, dup, l, f)
    if who.end_with?("other")
      lie(who, line, l, f, "the other parent is told it is theirs") if dup.match?(/\byour (?:card|credit|bank)\b|\byou (?:pay|owe|get)\b/i)
      lie(who, line, l, f, "the other parent reads how much credit is left") if dup.match?(/credit/) && dup.match?(/, [\d.]+ left|\d left/)
    end
  end

  def mins(text) = text[/(\d+) h/, 1].to_i * 60 + text[/(\d+) min/, 1].to_i

  # The price, the code and the credit on a lesson's page make what the card pays or paid.
  def sums(who, lines, l, f)
    return unless who.start_with?("app ") && l.rate_cents.positive?

    row = ->(label) { lines.find { _1.start_with?("#{label}: ") } }
    price = row["Price"]
    distance = amounts(row["Distance charge"].to_s, /#{A}/).first.to_i
    least = l.fee ? minimum(l.fee) : minimum(Fees.now)
    if f.status == "confirmed" && price && f.used.zero?
      whole = price(l, l.duration_minutes - f.reserved)
      after, off = price.match(/#{A} \(#{A} off with/)&.captures&.map { cents(_1) }
      lie(who, price, l, f, "the price and what the code takes off make #{after.to_i + off.to_i}, not #{whole}") if after && after + off != whole
      lie(who, price, l, f, "price, not #{whole}") if !after && whole.positive? && amounts(price, /#{A}/).first != whole && l.promo_code_id.nil?
    end
    trip = f.status == "cancelled" && !l.surcharge_when_no_trip ? 0 : l.surcharge_cents
    code = row["Promo code"]
    if code && f.taken.positive? && l.unpaid_charge.nil?
      off = amounts(code, /#{A} off/).first
      full = amounts(price, /#{A}/).first
      due = full - price(l, l.duration_minutes) + price(l, l.duration_minutes - f.used) - off + trip
      due = [ due, least ].max
      lie(who, "#{price} / #{code} / #{row['Distance charge']} / #{row['Payment']}", l, f, "the rows make #{due}") if (due - f.taken).abs > 1
      lie(who, "#{row['Distance charge'].inspect}", l, f, "no distance charge is shown") if trip.positive? && distance.zero?
    elsif f.taken.positive? && l.unpaid_charge.nil? && l.card_payments.none?(&:taken_early_at)
      due = [ price(l, l.duration_minutes - f.used) + trip, least ].max
      lie(who, lines.grep(MONEY).join(" / "), l, f, "taken, not #{due}") if due != f.taken && l.promo_code_id.nil?
    end
  end

  def minutes_claims(who, line, l, f)
    return if l.status == "waiting_for_coach"

    line.scan(/((?:\d+ h ?)?(?:\d+ min )?)of (?:\w+'s |your )?credit reserved/) { |(m)| lie(who, line, l, f, "credit reserved") unless mins(m) == f.reserved }
    line.scan(/((?:\d+ h ?)?(?:\d+ min )?)of (?:\w+'s )?credit used/) { |(m)| lie(who, line, l, f, "credit used") unless mins(m) == f.used }
    line.scan(/([\d.]+) (?:of \w+'s )?credits? used/) { |(n)| lie(who, line, l, f, "credit used") unless (n.to_f * 60).round == f.used || f.status == "confirmed" }
    line.scan(/([\d.]+) (?:of \w+'s )?credits? refunded(?:, ([\d.]+) left)?/) { |(n, _)| lie(who, line, l, f, "credit refunded") unless (n.to_f * 60).round <= f.given + f.returned + 1 }
  end

  # The website and the app say the same money.
  def same_words(web, app, l, who)
    have = web.join(" \n ")
    missing = app.select { |s| s.match?(/S\$|credit|charged/) && s.length > 6 }.reject { |s| have.include?(s) || have.include?(s.split(": ", 2).last.to_s) }
    missing.each { |s| note("only in the app, #{who}", s, l, facts(l)) }
  end

  # What it is to cost: the sentence of the last page read before the money was taken, against what was taken.
  def forecasts(pages, l, f)
    key = [ l.duration_minutes, l.rate_cents, l.surcharge_cents, l.promo_code_id, f.reserved + f.used, l.payer_id, f.status == "cancelled" ]
    lines = pages["app payer"]
    said = lines.grep(/\APrice: /).flat_map { amounts(_1.gsub(/\([^)]*\)/, ""), /#{A}/) }.last(1) if f.status == "confirmed"
    said = [ said.first + l.surcharge_cents ] if said&.any? && lines.any? { _1.start_with?("Distance charge: ") }
    held = lines.flat_map { amounts(_1, /#{A} is held on your card, not taken. It is charged/) + amounts(_1, /#{A} is charged when the lesson ends/) }.uniq if f.status == "confirmed"
    paid_by_us = pages["coach"].flat_map { amounts(_1, /HiCoach pays you #{A}/) }.first if f.status == "confirmed"
    was = @claims[l.id]
    if was && was[:key] == key && f.status == "completed" && f.taken + f.owed > 0
      wrong("the lesson's price said before is what the card pays", "#{title(l)}: said #{was[:said]}, #{f.taken} taken, #{f.owed} owed") if was[:said].any? && was[:said] != [ f.taken + f.owed ]
      wrong("what is charged when the lesson ends is what is charged", "#{title(l)}: said #{was[:held]}, #{f.taken} taken, #{f.owed} owed") if was[:held].any? && was[:held] != [ f.taken + f.owed ]
      home, _, reserved, long, rate = (@home_earn || {})[l.id]
      home = nil unless [ long, rate ] == [ l.duration_minutes, l.rate_cents ]
      got = CoachEarning.where(lesson_id: l.id, source: %w[lesson_charge promo_code promo_code_returned]).sum(:amount_cents)
      wrong("the coach earns what Home said", "#{title(l)}: said #{home}, got #{got}") if home && reserved == f.used && l.unpaid_charge.nil? && was[:said] == [ f.taken ] && got != home
      got = CoachEarning.where(lesson_id: l.id, source: %w[promo_code promo_code_returned]).sum(:amount_cents)
      wrong("HiCoach pays the coach what the page said for its code", "#{title(l)}: said #{was[:earn]}, got #{got}") if was[:earn] && f.taken > 0 && l.unpaid_charge.nil? && got != was[:earn]
    end
    @claims[l.id] = { key: key, said: said || [], held: held || [], earn: paid_by_us } if f.status == "confirmed"
  end

  # What a page said just before someone pressed: the cancel page, for the one who pressed.
  def said_before(l, f)
    words, at, = @said[l.id]
    return unless words && f.status == "cancelled" && (f.taken + f.owed > 0 || now > at + 40.minutes) && !@bank.down

    @said.delete(l.id)
    note("cancel page", words, l, f)
    cents = amounts(words, /(?:you pay|is charged|the|pays|for) #{A}(?! (?:already|distance))/i).sum
    return if words.match?(/already taken/)

    wrong("the cancel page says what cancelling costs, and that is what it costs", "#{title(l)}, at #{at.in_time_zone("Asia/Singapore")}: said \"#{words}\", #{f.taken} taken and #{f.owed} owed", "cancel page #{words}") if cents != f.taken + f.owed
  end

  # What the coach's cancel sheet said, summed over the lessons it cancelled, once their money is settled.
  def coach_said
    words, ids, at = @coach_said
    return if words.nil? || @bank.down || now < at + 40.minutes

    @coach_said = nil
    lessons = Lesson.where(id: ids).includes(:card_payments, :unpaid_charge, :credit_uses, :cancellation).to_a
    all = lessons.map { facts(_1) }
    note("coach cancel sheet", words, lessons.first, all.first)
    said = amounts(words, /(?:is charged|owes HiCoach|owes|pays) #{A}/).first.to_i
    got = all.sum { _1.taken + _1.owed }
    detail = "said \"#{words}\"; taken and owed #{got}, credit given #{all.sum(&:given)}, back #{all.sum(&:returned)}, used #{all.sum(&:used)}"
    wrong("the coach's cancel sheet says what is charged", detail, "coach cancel sheet #{words}") if said != got && lessons.none? { _1.card_payments.any?(&:taken_early_at) }
    gets = words.scan(/gets ((?:\d+ h ?)?(?:\d+ min )?)of credit/).sum { |(m)| mins(m) }
    wrong("the coach's cancel sheet says what credit the payer gets", detail, "coach cancel sheet credit #{words}") if gets != all.sum(&:given) && lessons.none? { _1.card_payments.any?(&:taken_early_at) }
    free = words.scan(/((?:\d+ h ?)?(?:\d+ min )?)of credit goes back/).sum { |(m)| mins(m) }
    wrong("the coach's cancel sheet says what credit goes back", detail, "coach cancel sheet back #{words}") if !words.include?("expired") && free != all.sum(&:returned) && all.sum(&:taken).zero? && all.sum(&:used).zero?
  end

  # The lists and the pages that aren't one lesson's.
  def read_around
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    seen = [ CardPayment, CreditBatch, CreditUse, UnpaidCharge, CoachEarning, CardRefund, Withdrawal, Lesson, PackagePurchase ].map { [ _1.count, _1.maximum(:updated_at) ] }
    return if seen == @around

    @around = seen
    read_around_now
    (@@time ||= Hash.new(0))[:around] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - began
  end

  def times = @@time

  def read_around_now
    lessons = mine.includes(:learner, :payer, :cancellation, :unpaid_charge, :credit_uses, :card_payments, :disagreement, :weather_report, :no_show_report).index_by(&:id)
    @rounds = @rounds.to_i + 1
    [ *@people, @dan ].each do |user|
      (user == @dan ? %w[home lessons/history] : %w[home lessons lessons/history packages card]).each do |page|
        data, = api(User.find(user.id), "/api/v1/student/#{page}")
        rows(data, lessons) { |line, l| who = "#{page} #{l.payer_id == user.id ? 'payer' : 'other'}"; f = facts(l); note(who, line, l, f); true_now(who, line, l, f) }
        strings(data).each { |line| note("#{page} (all)", line, nil, Facts.new) }
        card_page(user, data) if page == "card"
        packages_page(user, data) if page == "packages"
      end
      (@rounds % 4 == 0 && user != @dan ? %w[/home /home/history /account/card /my/packages] : []).each { |path| web(User.find(user.id), path).each { |line| note("web #{path}", line, nil, Facts.new) } }
    end
    %w[home wallet requests packages].each do |page|
      data, = api(@mia.user, "/api/v1/coach/#{page}")
      rows(data, lessons) { |line, l| f = facts(l); note("coach #{page}", line, l, f); true_now("coach #{page}", line, l, f) }
      strings(data).each { |line| note("coach #{page} (all)", line, nil, Facts.new) }
      wallet_page(data) if page == "wallet"
    end
    PackagePurchase.packages.paid.where(coach_profile: @mia).each do |b|
      _, lines = api(User.find(b.payer_id), "/api/v1/student/packages")
      note("package page", lines.grep(MONEY).join(" / "), nil, Facts.new)
    end if @rounds % 5 == 0
    [ "/admin/unpaid_lessons", "/admin/disagreements", *(@rounds.even? ? @people.map { "/admin/students/#{_1.id}" } : []), *(@rounds % 5 == 0 ? [ "/admin/coaches/#{@mia.id}" ] : []) ].each do |path|
      staff_page(path).each do |line|
        note("staff #{path.sub(/[0-9a-f-]{36}/, 'ID')}", line, nil, Facts.new)
        next unless line =~ /\ASpent: #{A}\.\z/

        spent, id = cents($1), path[/[0-9a-f-]{36}/]
        ids = CardPayment.where(payer_id: id).where.not(lesson_id: nil).pluck(:intent_id).compact
        took = (@bank.captured.select { ids.include?(_1.first) }.sum(&:last) + @bank.early.slice(*ids).values.sum)
        note("staff spent", "Spent S$#{spent / 100.0}, took S$#{took / 100.0}, back #{@bank.refunds.values.select { |r| ids.include?(r[:intent_id]) }.sum { _1[:amount_cents] } / 100.0}, start #{@world[:start]}", nil, Facts.new) if spent != took
      end
    end
  end

  def rows(data, lessons, &block)
    case data
    when Hash
      l = lessons[data["lesson_id"]] || lessons[data["id"]]
      strings(data).each { block.call(_1, l) } if l
      data.each_value { rows(_1, lessons, &block) } unless l
    when Array then data.each { rows(_1, lessons, &block) }
    end
  end

  def card_page(user, data)
    owed = UnpaidCharge.owing.where(payer_id: user.id).to_a
    said = strings(data).flat_map { amounts(_1, /#{A}/) }
    note("what staff picked", @staff_said[1], Lesson.find(@staff_said[0]), facts(Lesson.find(@staff_said[0]))) if @staff_said && mine.exists?(@staff_said[0])
    owed.each { |u| wrong("the card page names what is owed", "#{user.name} owes #{u.amount_cents}, the page says #{strings(data).grep(/S\$/)}") unless said.include?(u.amount_cents) || said.include?(owed.sum(&:amount_cents)) }
  end

  # The credit lines on "Packages" and Home, and what a renewal takes.
  def packages_page(user, data)
    lines = strings(data)
    left = CreditBatch.where(payer_id: user.id, coach_profile: @mia).bookable(now.in_time_zone("Asia/Singapore").to_date).includes(:credit_uses).sum(&:left_minutes)
    said = lines.grep(/\A(?:\d+ h ?)?(?:\d+ min )?of credit[ ,]/).map { mins(_1[/\A.*?of credit/]) }.sum
    wrong("the packages page says the credit left", "#{user.name}: #{lines.grep(/of credit/)}, and #{left} min can be booked with") if said != left && (said.positive? || left.positive?) && lines.none? { _1.include?("on lessons you've booked") }
    lines.flat_map { amounts(_1, /once that is booked, #{A} is taken/) }.each { |cents| (@renewal_said ||= {})[user.id] = [ cents, now ] }
    lines.flat_map { amounts(_1, /It last renewed on [^.]* for #{A}/) }.each do |cents|
      wrong("the packages page says what the last renewal took", "#{user.name}: #{cents}") if PackagePurchase.packages.paid.where(payer_id: user.id).where.not(renewed_from_id: nil).none? { _1.charged_cents == cents }
    end
  end

  def wallet_page(data)
    earned = CoachEarning.where(coach_profile: @mia).sum(:amount_cents) - @mia.withdrawals.sum(:amount_cents)
    wallet = data["wallet"] || data
    said = wallet["available_cents"].to_i + wallet["pending_cents"].to_i
    wrong("the wallet shows what is earned and not yet asked for", "#{said}, not #{earned}") if said != earned
  end

  # Notices and emails, as they are sent.
  def read_told(lessons)
    by = lessons.index_by(&:id)
    fresh = @push.sent.drop(@told.to_i)
    @told = @push.sent.size
    fresh.each do |device, m|
      line = "#{m.title} / #{m.body}"
      if line =~ /bought .* for #{A}\.|renewed: #{A} was charged to your card|Your payment of #{A} for/
        cost = cents($1 || $2 || $3)
        if $2 && (was = (@renewal_said || {})[device.allowlisted_jwt.user_id])
          wrong("a renewal takes what the page said", "said #{was[0]}, took #{cost}") if was[0] != cost
        end
        wrong("a notice about a package names what was paid", line, "package notice #{line}") unless PackagePurchase.packages.paid.where(coach_profile: @mia).any? { _1.charged_cents == cost }
      end
      wrong("a notice names what was paid out", line) if line =~ /#{A} was paid to your/ && @bank.payouts.values.none? { _1[:amount_cents] == cents($1) && _1[:state] == "PAID" }
      l = by[m.address.to_s[%r{lessons/([0-9a-f-]{36})}, 1]]
      user = User.find(device.allowlisted_jwt.user_id)
      who = user == @mia.user ? "notice coach" : (l && l.payer_id != user.id ? "notice other" : "notice payer")
      line = "#{m.title} / #{m.body}"
      if l.nil? then note("#{who} (no lesson)", line, nil, Facts.new)
      else
        f = facts(l)
        note(who, line, l, f)
        told_true(who, line, l, f)
      end
    end
    mails = ActionMailer::Base.deliveries.drop(@mails)
    @mails = ActionMailer::Base.deliveries.size
    mails.each { |mail| "#{mail.subject}\n#{(mail.text_part || mail).body.decoded}".split("\n").map(&:squish).each { |line| note("email", line, nil, Facts.new) } }
  end

  def told_true(who, line, l, f)
    amounts(line, /#{A} (?:is )?held on/).each { lie(who, line, l, f, "held") unless f.held.include?(_1) }
    lie(who, line, l, f, "nothing charged") if line.match?(/nothing is charged/i) && f.status == "cancelled" && f.taken > 0 && f.back_done + f.back_going < f.taken && !line.match?(/credit/)
    lie(who, line, l, f, "the other parent is told it is theirs") if who == "notice other" && line.match?(/\byour (?:card|credit|bank)\b|\byou (?:pay|owe|get)\b/i)
    (@noted ||= {})[[ l.id, who ]] = [ line, l.status ]
  end
end
