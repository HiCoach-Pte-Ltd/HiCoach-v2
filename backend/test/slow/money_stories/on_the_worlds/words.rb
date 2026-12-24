# What everyone reads in the worlds, against what the stand-in bank took. Scratch only.
module Words
  MONEY = /S\$|charg|credit|\bheld|\bhold|\bpaid?\b|\bpays\b|\bfree\b|refund|went back|goes back|going back|comes back|\bowe|bank|settle/i
  A = 'S\$([\d,]+(?:\.\d\d)?)'
  Seen = Struct.new(:count, :example, :who)
  F = Struct.new(:status, :reason, :stage, :held, :let, :takes, :back, :going, :disputed, :owed, :paid_to, :reserved, :used, :given, :returned, :over, :pstat, :gone, :old, keyword_init: true)

  def cents(s) = (s.delete(",").to_r * 100).to_i
  def amounts(line, re) = line.scan(re).flatten.compact.map { cents(_1) }

  def build_world(**o)
    super
    @cat, @tally2, @sent_before, @last_read, @webs, @said_receive, @link_states, @wsaid = {}, Hash.new(0), 0, now - 1.minute, {}, {}, Hash.new(0), {}
    @all_people = @students + @coaches.map(&:user)
    @all_people.each_with_index { |u, i| u.update_columns(whatsapp_number: "+6591#{format('%06d', i)}") if u.whatsapp_number.blank? }
    Push.current = @push = Push::Fake.new
    sim, late = self, @late = {}
    @push.define_singleton_method(:deliver) { |device, m| late[sent.size] = sim.gone_now(device); super(device, m) }
    @phones = {}
    @all_people.each { phone(_1) }
    @bank.quietly { @coaches.each { |c| receive_lines(c) } }
  end

  def phone(u)
    jwt = AllowlistedJwt.create!(user: u, jti: SecureRandom.uuid, aud: "app", exp: now + 400.days)
    PushDevices.record(jwt, token: t = "fcm-#{SecureRandom.hex(8)}", platform: "ios", allows_notifications: true, allows_alarm: false, app_version: "2.0.0 (41)")
    @phones[t] = u.id
  end

  def gone_now(device) = @gone[@phones[device.token]]

  def safely
    yield
  rescue StandardError => e
    lie("THE READER BROKE", "#{e.class} #{e.message[0, 200]} #{e.backtrace.grep(/worlds2|backend\/app/).first(4)}", e.message[0, 60])
    @last_read = now
  end

  # --- reading ---
  def page_session(user)
    @webs[user.id] ||= ActionDispatch::Integration::Session.new(Rails.application).tap do |s|
      s.host!("www.example.com")
      s.post "/auth/password", params: { email: user.email, password: "sim-password-1", return_to: "/home" }
      @tally2["web sign-in #{s.response.status}"] += 1
    end
  end

  def stranger = @stranger ||= ActionDispatch::Integration::Session.new(Rails.application).tap { _1.host!("www.example.com") }

  def web(user, path)
    s = user ? page_session(user) : stranger
    s.get path
    code = s.response.status
    if user && code == 302 && s.response.location.to_s.match?(/sign|auth/) && !@again
      @webs.delete(user.id); @again = true
      return web(user, path).tap { @again = false }
    end
    return [] if [ 302, 303, 404 ].include?(code)
    lie("a page fails", "#{user&.name} #{path}: #{code}") unless code == 200
    html_words(s.response.body)
  end

  def html_words(body)
    doc = Nokogiri::HTML(body)
    doc.css("script,style,template,head,nav,svg").remove
    doc.css("br").each { _1.replace("\n") }
    rows = doc.css("tr").map { |tr| tr.css("th,td").map { _1.text.squish }.join(": ") }
    doc.css("table").remove
    dls = doc.css("dl").flat_map { |dl| dl.css("dt").map { |dt| "#{dt.text.squish}: #{dt.xpath('following-sibling::dd[1]').text.squish}" } }
    doc.css("dl").remove
    doc.css("p,li,h1,h2,h3,h4,div,section,summary,button,a").each { _1.add_child("\n"); _1.add_previous_sibling("\n") }
    (rows + dls + doc.text.split("\n").map(&:squish)).reject(&:empty?).uniq
  end

  def strings(data, key = nil)
    case data
    when Hash then data.flat_map { |k, v| k == "label" && data.key?("value") ? [ "#{v}: #{data['value']}" ] : strings(v, k) }
    when Array then data.flat_map { strings(_1, key) }
    when String then [ data.squish ]
    else []
    end.uniq
  end

  def every(data) = data.is_a?(Hash) ? data.values.flat_map { every(_1) } : data.is_a?(Array) ? data.flat_map { every(_1) } : data.is_a?(String) ? [ data.squish ] : []

  def app(user, path) = (a = call(:get, user, path)).ok? ? strings(a.body) : (@tally2["app #{a.status} #{path[/\A\w+\/\w+/]}"] += 1; [])

  def staff_read(path)
    @staff_s ||= admin_session
    @staff_s.get "/admin/#{path}"
    if @staff_s.response.status == 302 then @staff_s = admin_session; @staff_s.get "/admin/#{path}" end
    lie("a page fails", "staff #{path}: #{@staff_s.response.status}") unless @staff_s.response.status == 200
    html_words(@staff_s.response.body)
  end

  # --- facts from the bank's own books ---
  def facts(x)
    lesson = x.is_a?(Lesson)
    ps = x.card_payments.to_a
    ids = ps.map(&:intent_id).compact
    refunds = @bank.refunds.values.select { ids.include?(_1[:intent_id]) }
    uses = lesson ? x.credit_uses.to_a : []
    t0, t1 = lesson ? [ x.starts_at, x.ends_at ] : [ x.group_class.starts_at, x.group_class.ends_at ]
    F.new(status: lesson ? x.status : "#{x.group_class.status}/#{x.status}#{'/late' if x.late?}", reason: lesson ? x.cancellation&.reason : [ x.cancelled_reason, x.group_class.cancelled_reason ].compact.join("/"),
          stage: now < t0 - 6.days ? "far" : now < t0 - 24.hours ? "week" : now < t0 ? "soon" : now < t1 ? "on" : "over",
          held: @bank.held.select { ids.include?(_1.first) }.map(&:last) | ids.select { @bank.status(_1) == "REQUIRES_CAPTURE" }.map { |i| @bank.book[i].amount } | ps.select { _1.status == "held" && @bank.book[_1.intent_id]&.let_go }.map(&:amount_cents), let: ids.select { @bank.status(_1) == "CANCELLED" }.map { |i| @bank.book[i].amount }, takes: ids.map { @bank.book[_1]&.taken.to_i }.select(&:positive?),
          back: refunds.select { %w[SETTLED ACCEPTED].include?(_1[:state]) }.sum { _1[:amount_cents] }, going: refunds.select { |r| r[:state] == "RECEIVED" || (r[:state] == "FAILED" && not_heard?(r, ps)) }.sum { _1[:amount_cents] } + CardRefund.where(card_payment_id: ps.map(&:id), status: "starting", airwallex_id: nil, created_at: (now - 20.minutes)..).sum(:amount_cents), # it leaves within 10 minutes
          disputed: ids.sum { @bank.book[_1]&.disputed.to_i }, owed: (x.unpaid_charge&.paid_at.nil? ? x.unpaid_charge&.amount_cents : 0).to_i, paid_to: x.unpaid_charge&.paid_to,
          reserved: uses.select(&:reserved?).sum(&:minutes), used: uses.select { _1.status == "used" }.sum(&:minutes), returned: uses.select(&:returned?).sum(&:minutes),
          given: lesson ? CreditBatch.where(lesson_id: x.id).sum(:minutes) : 0, over: LeftOverPayment.open.where(card_payment: ps).sum(:amount_cents),
          pstat: ps.map { "#{_1.status}#{'!' if _1.taken_early_at}" }.sort.join(","),
          old: (true if lesson && x.paid_in_old_app), gone: [ @gone[x.payer_id], @gone[(lesson ? coach_of(x) : @coach_by_id[x.group_class.coach_profile_id]).user_id] ].compact.join("/").presence)
  end

  def fs(f) = f.to_h.reject { |_, v| v.nil? || v == 0 || v == [] }.map { |k, v| "#{k}=#{v}" }.join(" ")

  def shape(line)
    line.gsub(/S\$[\d,.]*\d/, "S$#").gsub(/\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)(day)? \d+ \w{3}\w*( \d{4})?/, "DAY").gsub(/\d+:\d\d [ap]m/, "TIME").gsub(/\b(Coach|Kid)\d+( #{World::FIRST.join('| ')})?/, "NAME")
        .gsub(/\b(#{World::FIRST.join('|')})\d*( Tan)?('s)?\b/, "NAME").gsub(/\d+(\.\d+)?/, "#").gsub(/NAME( Tan| NAME)/, "NAME")
  end

  def see(who, line, about, f)
    tag = f && [ ("gone=#{f.gone}" if f.gone), ("disputed" if f.disputed.to_i.positive?), ("old" if f.old) ].compact.join(" ").presence
    return unless line.match?(MONEY) || (f&.gone && !who.start_with?("staff"))
    k = [ [ who, tag && "[#{tag}]" ].compact.join(" "), shape(line) ]
    s = @cat[k] ||= Seen.new(0, "#{now.in_time_zone.strftime('%F %H:%M')} #{line} || #{about} #{f && fs(f)}")
    s.count += 1
  end

  def lie(rule, detail, sign = nil)
    key = "#{rule} #{sign || shape(detail)[0, 160]}"
    @lies ||= Hash.new(0)
    @lies[key] += 1
    return if @lies[key] > 2
    @log.puts "WORDS #{now.in_time_zone.strftime('%F %H:%M')} #{rule} | #{detail}"
    (@wordsout ||= File.open("#{File.dirname(@log.path)}/words-#{SEED}#{ENV['TAG']}.txt", "w").tap { _1.sync = true }).puts "#{now.in_time_zone.strftime('%F %H:%M')} #{rule} | #{detail}"
  end

  def true_now(who, line, about, f)
    bad = ->(why) { lie(why, "#{about} [#{who}] \"#{line}\" but #{fs(f)}", "[#{who}] #{f.status} #{shape(line)}") }
    amounts(line, /#{A} (?:is )?held on/).each { bad.("held") unless f.held.include?(_1) } unless line.match?(/when you accept|days before|was let go/)
    amounts(line, /#{A} held on [^.]* was let go/).each { bad.("let go") unless f.let.include?(_1) }
    amounts(line, /#{A} (?:was )?charged to/).each { bad.("charged") unless f.takes.include?(_1) }
    amounts(line, /#{A} went back/).each { bad.("went back") unless [ f.back, f.back + f.going ].include?(_1) }
    amounts(line, /#{A} is going back/).each { bad.("going back") unless f.back + f.going == _1 }
    amounts(line, /#{A} not paid yet/).each { bad.("owed") unless f.owed == _1 }
    amounts(line, /#{A} taken back by the bank/).each { bad.("taken back") unless f.disputed == _1 }
    bad.("the bank has it, and the page doesn't say") if line.start_with?("Payment: ") && line.match?(/charged to/) && f.disputed.positive? && !line.include?("taken back by the bank")
    amounts(line, /asked to settle (?:the other )?#{A}/).each { bad.("left over") unless f.over == _1 }
    if f.status.match?(/cancelled|declined/) && line.match?(/nothing (?:is |was )?charged|isn't charged|nobody is charged/i) && !line.match?(/isn't charged if|A week with fewer/i)
      bad.("nothing charged") if f.takes.sum - f.back - f.going > 0 && !line.match?(/came back|credit/) && !f.pstat.include?("credited")
    end
    bad.("another is told it is theirs") if who.end_with?("other") && line.match?(/\byour (?:card|credit|bank)\b|\byou (?:pay|owe|get)\b/i)
    line.scan(/([\d.]+) (?:of \w+'s )?credits? used/) { |(n)| bad.("credit used") unless (n.to_f * 60).round == f.used || (f.status == "confirmed" && f.stage == "over") || f.old }
    # Money taken early beside credit (#1792): reserved until the lesson is over, and not even that before the student confirms.
    if (m = line.match(/\A(?:(\d+) h)? ?(?:(\d+) min)? of credit (reserved|once \w+ confirms), S\$[\d.,]+ charged to/))
      bad.("credit reserved") unless f.stage != "over" && (m[3] == "reserved" ? f.status != "waiting_for_student" && f.reserved == m[1].to_i * 60 + m[2].to_i : f.status == "waiting_for_student" && f.reserved.zero?)
      @tally2["coach reads credit #{m[3].split.first} beside money taken early"] += 1
    end
  end

  def read_pages(pages, about, f)
    pages.each { |who, lines| lines.each { |l| see(who, l, about, f); true_now(who, l, about, f) if l.match?(MONEY) } }
    %w[payer other].each do |w|
      next unless (web = pages["web #{w}"]) && (ap = pages["app #{w}"]) && web.any? && ap.any?
      all = web.join(" \n ")
      ap.select { _1.match?(/S\$|credit|charged/) && _1.length > 6 }.reject { |s| all.include?(s) || all.include?(s.split(": ", 2).last.to_s) }.each { |s| see("only in the app #{w}", s, about, f) }
    end
  end

  def others(learner_id, payer_id) = GuardianLink.where(learner_id: learner_id).where.not(parent_id: payer_id).pluck(:parent_id).filter_map { @by_id[_1] }.reject { @gone[_1.id] }

  LESSON_WITH = %i[cancellation unpaid_charge credit_uses learner].freeze
  def read_lesson(l)
    f = facts(l)
    payer, coach = @by_id[l.payer_id], coach_user(coach_of(l))
    pages = { "staff lesson" => staff_read("lessons/#{l.id}") }
    pages.merge!("web payer" => web(payer, "/home/lessons/#{l.id}"), "app payer" => app(payer, "student/lessons/#{l.id}")) if payer && !@gone[payer.id]
    others(l.learner_id, l.payer_id).first(1).each { |o| pages.merge!("web other" => web(o, "/home/lessons/#{l.id}"), "app other" => app(o, "student/lessons/#{l.id}")) }
    pages["coach"] = app(coach, "coach/lessons/#{l.id}") unless @gone[coach.id]
    @tally2["lesson read"] += 1
    @tally2["lesson read, someone gone (#{f.gone})"] += 1 if f.gone
    @tally2["lesson read, disputed"] += 1 if f.disputed.positive?
    read_pages(pages, name_of(l), f)
  end

  def read_place(p)
    f = facts(p)
    c = p.group_class
    payer, coach = @by_id[p.payer_id], coach_user(coach_of(c))
    about = "place #{p.id[0, 8]} (#{payer&.name} for #{p.learner.name}, class #{c.id} #{c.starts_at.in_time_zone.strftime('%-d %b %H:%M')}#{' weekly' if c.group_class_series_id})"
    week = c.group_class_series_id ? "?week=#{c.starts_at.in_time_zone.to_date.iso8601}" : ""
    pages = { "staff class" => staff_read("group_classes/#{c.id}") }
    pages.merge!("class web payer" => web(payer, "/g/#{c.shared_code}#{week}"), "class app payer" => app(payer, "student/group_classes/#{c.shared_code}#{week}")) if payer && !@gone[payer.id]
    others(p.learner_id, p.payer_id).first(1).each { |o| pages.merge!("class web other" => web(o, "/g/#{c.shared_code}#{week}")) }
    pages["coach class"] = app(coach, "coach/group_classes/#{c.id}") unless @gone[coach.id]
    @tally2["class place read"] += 1
    # a page can hold two of the family's places: only one at a time is checked
    mine = GroupClassPlace.where(group_class_id: c.id, payer_id: p.payer_id).count
    pages.each { |who, lines| lines.each { |l| see(who, l, about, f); true_now(who, l, about, f) if mine == 1 && who.start_with?("class web payer", "class app payer") && l.match?(MONEY) && !l.include?("'s card") } }
    said = pages["class web payer"].to_a.join(" ")
    if mine == 1 && f.stage == "over" && f.takes.sum.positive? && f.pstat.include?("charged") && !@gone[payer&.id] && said.present?
      lie("a class that is over doesn't say what was charged", "#{about} #{pages['class web payer'].grep(MONEY).first(6).inspect} but #{fs(f)}") unless said.include?("#{Copy.money(f.takes.sum)} charged") || (f.status.include?('late') && said.include?("pay #{Copy.money(f.takes.sum)} for"))
    end
  end

  def read_link(link)
    l = link.first_lesson or return
    f = facts(l)
    state = LessonLinks::Page.new(link, nil, now: now).state
    payer = @by_id[link.claimed_by_id || l.payer_id]
    coach = coach_user(@coach_by_id[link.coach_profile_id])
    path = "/l/#{link.display_code}"
    pages = { "link signed out" => web(nil, path) }
    pages.merge!("link web payer" => web(payer, path), "link app payer" => app(payer, "student/lesson_links/#{link.display_code}")) if payer && !@gone[payer.id]
    pages["link another"] = web(o = pick(live_students), path)
    pages["link coach"] = web(coach, path) unless @gone[coach.id]
    st = payer ? LessonLinks::Page.new(link, payer, now: now).state : state
    @link_states[[ link.id, st ]] += 1
    @tally2["link read: #{st}#{' weekly' if link.recurring_series}"] += 1
    if st == :waiting && payer
      @wsaid[link.id] = LessonLinks::Page.new(link, payer, now: now).shown_cents
    end
    pages.each { |who, lines| lines.each { |x| see(who, x, "link to #{name_of(l)} #{st}", f); true_now(who == "link another" || who == "link signed out" ? "#{who} other" : who, x, "link to #{name_of(l)} #{st}", f) if x.match?(MONEY) && who != "link signed out" && !(o == payer && who == "link another") && !(who == "link another" && l.payer_id.nil?) && who != "link another" } }
  end

  # It failed and HiCoach asks about it at a later run; the closing looks for one it never heard of.
  def not_heard?(refund, payments) = CardRefund.under_way.exists?(airwallex_id: @bank.refunds.key(refund))

  # --- after each half hour ---
  def read_changed
    return if @bank.down
    from, to = @last_read, now
    at = now.dup
    ids = Lesson.where(updated_at: from..).ids | [ CardPayment, CreditUse, UnpaidCharge, Cancellation, WeatherReport, StudentWeatherReport, NoShowReport, Disagreement ].flat_map { |m| m.where(updated_at: from..).where.not(lesson_id: nil).pluck(:lesson_id) }
    changed = [ CardRefund, CardDispute, LeftOverPayment ].flat_map { |m| m.where(updated_at: from..).where.not(card_payment_id: nil).pluck(:card_payment_id) }
    ids |= CardPayment.where(id: changed).pluck(:lesson_id).compact
    (@gone.keys - (@read_gone ||= [])).each do |id|
      @read_gone << id
      theirs = Lesson.where(payer_id: id).or(Lesson.where(coach_profile_id: @coaches.select { _1.user_id == id }.map(&:id)))
      ids |= theirs.order(starts_at: :desc).limit(25).ids
    end
    @read_gone &= @gone.keys
    ids |= Lesson.where(ends_at: from..to).ids | Lesson.where(starts_at: from..to).ids
    Lesson.where(id: ids).includes(*LESSON_WITH, :card_payments).order(:starts_at, :id).each { |l| read_lesson(l) }
    pids = GroupClassPlace.where(updated_at: from..).ids | [ CardPayment, UnpaidCharge, NoShowReport ].flat_map { |m| m.where(updated_at: from..).where.not(group_class_place_id: nil).pluck(:group_class_place_id) }
    pids |= CardPayment.where(id: changed).pluck(:group_class_place_id).compact
    pids |= GroupClassPlace.where(group_class_id: GroupClass.where(updated_at: from..).or(GroupClass.where(ends_at: from..to)).select(:id)).ids
    GroupClassPlace.where(id: pids).includes(:card_payments, :unpaid_charge, :learner, :group_class).order(:created_at, :id).each { |p| read_place(p) }
    read_waits(from)
    LessonLink.where(updated_at: from..).or(LessonLink.where(id: ids.any? ? LessonLink.joins(:lesson).where(lessons: { id: ids }).select(:id) : [])).order(:created_at, :id).each { |k| read_link(k) } rescue (raise unless $!.message.include?("lesson"))
    raise "the clock moved" if now != at
    @last_read = to
    told
  end

  def read_waits(from)
    GroupClassWait.where(updated_at: from..).includes(:group_class).each do |w|
      u = @by_id[w.try(:user_id) || w.try(:payer_id)] or next
      next if @gone[u.id]
      @tally2["waiting list read"] += 1
      web(u, "/g/#{w.group_class.shared_code}").each { see("class web waiting", _1, "wait #{w.id[0, 8]}", nil) }
    end
  end

  # Notices and emails as they go.
  def told
    @push.sent.drop(@sent_before).each_with_index do |(device, m), i|
      user = User.find(@phones.fetch(device.token))
      line = "#{m.title} / #{m.body}"
      l = Lesson.find_by(id: m.address.to_s[%r{lessons/([0-9a-f-]{36})}, 1])
      who = user.roles.include?("coach") ? "notice coach" : (l && l.payer_id != user.id ? "notice other" : "notice")
      f = l && facts(l)
      see(who, line, l ? name_of(l) : "#{user.name} #{m.address}", f)
      true_now(who, line, name_of(l), f) if l && line.match?(MONEY)
      lie("a notice reaches someone who is gone", "#{user.name} (#{@gone[user.id]}) #{line}") if @late[@sent_before + i]
      amounts(line, /#{A} (?:was paid|is on its way) to your/).each { |c| lie("a payout notice", line) if @bank.payouts.values.none? { |p| p[:amount_cents] == c } }
    end
    @tally2["notices"] += @push.sent.size - @sent_before
    @sent_before = @push.sent.size
    mails = ActionMailer::Base.deliveries
    @mail_at = 0 if @mail_at.to_i > mails.size
    mails.drop(@mail_at.to_i).each do |mail|
      @tally2["emails"] += 1
      "#{mail.subject}\n#{(mail.text_part || mail).body.decoded}".split("\n").map(&:squish).each { |x| see("email", x, Array(mail.to).first, nil) }
    end
    @mail_at = mails.size
  end

  # --- each evening ---
  def evening
    return if @bank.down
    day = now - 1.day
    touched = [ CardPayment, UnpaidCharge, CreditBatch ].flat_map { _1.where(updated_at: day..).pluck(:payer_id) } | PackagePurchase.where(updated_at: day..).pluck(:payer_id) | CreditBatch.where(id: CreditUse.where(updated_at: day..).select(:credit_batch_id)).pluck(:payer_id)
    touched.filter_map { @by_id[_1] }.uniq.each do |u|
      staff_read("students/#{u.id}").each { see("staff student", _1, u.name, nil) }
      next if @gone[u.id]
      %w[home lessons/history packages card].each { |pg| app(u, "student/#{pg}").each { |x| see("app #{pg}", x, "#{u.name}", nil) } }
      %w[/home /home/history /account/card /account].each { |pg| web(u, pg).each { |x| see("web #{pg}", x, u.name, nil) } }
      packages_of(u)
    end
    @coaches.each do |c|
      staff_read("coaches/#{c.id}").each { see("staff coach", _1, c.slug, nil) }
      next if @gone[c.user_id]
      %w[home wallet requests packages students_away earnings].each { |pg| app(coach_user(c), "coach/#{pg}").each { |x| see("coach #{pg}", x, c.slug, nil) } }
      receive_lines(c)
      wallet(c)
    end
    %w[unpaid_lessons disputes disagreements payouts].each { |pg| staff_read(pg).each { see("staff #{pg}", _1, "", nil) } }
    disputes_page
    owed_pages
  end

  def owed_pages
    UnpaidCharge.owing.for_card.group_by(&:payer_id).each do |id, list|
      u = @by_id[id]
      next if u.nil? || @gone[id]
      said = app(u, "student/card").flat_map { amounts(_1, /#{A}/) }
      lie("the card page names what is owed", "#{u.name} owes #{list.map(&:amount_cents)}, said #{said}") unless list.all? { said.include?(_1.amount_cents) } || said.include?(list.sum(&:amount_cents))
    end
  end

  def disputes_page
    text = staff_read("disputes").join(" ")
    CardDispute.all.each { |d| @tally2["dispute #{d.stage} #{d.status} of a #{d.card_payment ? (d.card_payment.lesson_id ? 'lesson' : 'class') : 'package'}#{' with a refund' if (d.card_payment || d.package_purchase).card_refunds.any?}, evenings"] += 1; lie("a dispute isn't on the page", d.inspect) unless text.include?(Copy.money(d.amount_cents)) }
  end

  def packages_of(u)
    lines = every(call(:get, u, "student/packages").body)
    left = CreditBatch.where(payer_id: u.id).bookable(now.in_time_zone.to_date).includes(:credit_uses).sum(&:left_minutes)
    said = lines.grep(/\A(?:\d+ h ?)?(?:\d+ min )?of (?:\w+ )?credit[ ,]/).sum { |x| m = x[/\A.*?credit/]; m[/(\d+) h/, 1].to_i * 60 + m[/(\d+) min/, 1].to_i }
    lie("the packages page says the credit left", "#{u.name} #{lines.grep(/of credit/)} and #{left} min can be booked with: #{lines.grep(/credit|package/i).first(12)}") if said != left && (said.positive? || left.positive?) && lines.none? { _1.include?("on lessons you've booked") }
  end

  def wallet(c)
    a = call(:get, coach_user(c), "coach/wallet").body
    w = a["wallet"] || a
    earned = CoachEarning.where(coach_profile: c).sum(:amount_cents) - c.withdrawals.sum(:amount_cents)
    lie("the wallet", "#{c.slug} says #{w['available_cents']} + #{w['pending_cents']}, earned #{earned}") if w["available_cents"].to_i + w["pending_cents"].to_i != earned
  end

  # "You receive S$..." on the coach's packages page, kept with each package as it was sold.
  def receive_lines(c)
    list = call(:get, c.user, "coach/packages")
    find = ->(d) { d.is_a?(Hash) ? (d.key?("receive_line") ? [ d ] : d.values.flat_map(&find)) : d.is_a?(Array) ? d.flat_map(&find) : [] }
    find.(list.body).each { |p| @said_receive[p["id"]] = [ *@said_receive[p["id"]], [ now, p["price_cents"], p["receive_line"] ] ].last(40) }
  end

  def check_receive
    PackagePurchase.packages.paid.where(promo_code_id: nil).find_each do |b|
      said = @said_receive[b.package_id]&.select { |at, price, _| at <= b.paid_at && price == b.price_cents }&.last or (@tally2["You receive: price changed the same day"] += 1; next)
      sum = amounts(said[2], /\AYou receive #{A}/).first or next
      earned = CoachEarning.where(package_purchase_id: b.id) rescue break
      got = earned.reject { _1.source.match?(/chargeback|refund|dispute|paid_back|returned/) }.sum(&:amount_cents)
      if b.payout == "upfront" then @tally2["You receive, upfront: compared"] += 1; lie("You receive, upfront", "#{b.id} said #{said[2]} got #{got} #{earned.map { [ _1.source, _1.amount_cents ] }}") if got != sum
      else
        batch = b.credit_batch
        if batch && (used = batch.credit_uses.select { _1.status == "used" }.sum(&:minutes)).positive? && (hour = amounts(said[2], /(?:about )?#{A} for each hour/).first)
          @tally2["You receive, per lesson: hours used so far, compared"] += 1
          part = earned.select { _1.source == "package_credit_used" }.sum(&:amount_cents)
          lie("You receive, for each hour", "#{b.id} said #{said[2]} used #{used} min, got #{part}") if (part - Rational(hour * used, 60)).abs > b.hours + batch.credit_uses.size
        end
        next unless batch && batch.credit_uses.none?(&:reserved?) && (batch.expires_on < now.to_date || batch.credit_uses.select { _1.status == "used" }.sum(&:minutes) >= batch.minutes)
        @tally2["You receive, per lesson: used up or expired, compared"] += 1
        lie("You receive, per lesson", "#{b.id} said #{said[2]} got #{got} #{earned.map { [ _1.source, _1.amount_cents ] }}; sent back #{b.paid_back_cents}, disputed #{@bank.book[b.intent_id]&.disputed}") if got + b.paid_back_cents != sum && @bank.book[b.intent_id]&.disputed.to_i.zero?
      end
    end
  end

  def finish_words
    check_receive
    dir = File.dirname(@log.path)
    File.write("#{dir}/catalog-#{SEED}#{ENV['TAG']}.txt", @cat.sort_by { |k, _| k }.map { |(w, sh), s| "#{w} | #{s.count} | #{sh}\n      e.g. #{s.example}" }.join("\n"))
    @link_states.keys.group_by(&:last).each { |st, l| @tally2["LINKS #{st}"] = l.map(&:first).uniq.size }
    @tally2["LINKS all"] = LessonLink.count
    @counts.each { |(a, b), n| @tally2["did #{a}"] += n if b == "ok" && a.match?(/\Astaff|\Adispute|cancel|weather|no_show|join|wait|leave|lesson_link|closure|late_cancel/) }
    File.write("#{dir}/tally-#{SEED}#{ENV['TAG']}.txt", @tally2.sort.map { |k, n| "#{n}\t#{k}" }.join("\n"))
    File.write("#{dir}/lies-#{SEED}#{ENV['TAG']}.txt", (@lies || {}).sort_by { -_2 }.map { |k, n| "#{n}\t#{k}" }.join("\n"))
  end
end
