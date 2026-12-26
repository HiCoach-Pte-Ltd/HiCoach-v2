# People who leave a screen open (the world "old_screens"). They read what the app shows, something changes, and then they press.
# A press does what the screen said, or nothing. Each screen meets each of its changes in turn, and "nothing changed" too: a press
# that is refused although the screen is still right is a finding as well.
#
# As the app does, the press sends back what the answer calls shown (or seen_, one_week_class, latest_purchase), as it came.
module OldScreens
  # Which changes a screen meets. time: free cancelling (or the 24 hours of a penalty point) is over by then. night: the weekly lesson
  # goes on by another week. phone: pressed on another phone already.
  MEETS = {
    cancel: %i[time moved gone parent cheaper phone same], cancel_all: %i[night moved gone same],
    coach_cancel: %i[time moved gone phone same], coach_cancel_mine: %i[time moved same], coach_cancel_all: %i[night moved same],
    skip_week: %i[time moved phone same], move: %i[time gone away same], accept_move: %i[time gone phone same], accept_weekly_move: %i[away same],
    holiday: %i[time more moved gone phone same], holiday_off: %i[phone same],
    coach_holiday: %i[time more moved gone phone same], coach_holiday_off: %i[phone same], coach_student_holiday: %i[time more moved same],
    class_join: %i[dearer place window gone away card same], class_wait: %i[dearer place same], class_leave: %i[time gone phone same], coach_class_cancel: %i[time joined phone same],
    late_choice: %i[joined phone same], class_terms: %i[dearer same], new_lesson: %i[away dearer same],
    price_sheet: %i[began raised dearer same], package_form: %i[dearer same],
    link: %i[place court window gone away card phone same], package: %i[shorter dearer removed booked card phone same],
    book: %i[window dearer taken away card phone same], accept_booking: %i[gone phone same], withdraw: %i[phone same]
  }.freeze
  Screen = Struct.new(:kind, :change, :who, :about, :read, :says, :press, :over, :due, :answer, :said, keyword_init: true)

  def meets = MEETS

  def build_world(...)
    super
    @open_screens, @old = [], Hash.new { |h, k| h[k] = Hash.new(0) }
    # A time that is nearly over is rare, so those are looked for at every moment of the day, and the others take turns.
    @next_timed, @next_screens = meets.flat_map { |kind, changes| changes.map { [ kind, _1 ] } }.shuffle(random: @r).partition { _1.last == :time }
  end

  def acts_this_tick(share)
    super
    return if @bank.down || Paused.cards_stopped?

    due, @open_screens = @open_screens.partition { _1.due <= now }
    due.each { |screen| @screen = screen; try(:press_old) }
    try(:book_confirmed)
    try(:open_timed)
    try(:open_screen)
  end

  def on_a_screen?(id) = @open_screens.any? { _1.about.id == id }

  def do_open_timed = open_next(@next_timed)
  def do_open_screen = open_next(@next_screens)

  # The next pair somebody can meet now. One that nobody can waits for its next turn.
  def open_next(pairs)
    kind, change = pair = pairs.shift
    pairs << pair
    found = send("screen_#{kind}", change) or return
    screen = Screen.new(kind: kind, change: change, **found)
    return if @gone[screen.who.id] || (change == :card && !card?(screen.who)) || @open_screens.any? { _1.about == screen.about }

    screen.answer = screen.read.call
    return unless screen.answer.ok? && (screen.said = screen.says.call(screen.answer.body))

    tomorrow = (now + 1.day).beginning_of_day + 9.hours
    screen.due = { time: screen.over && screen.over + (1 + @r.rand(15)).minutes, night: tomorrow }[change] || now + (20 + @r.rand(400)).minutes
    @open_screens << screen
  end

  def do_press_old
    s = @screen
    name = "#{s.kind}, #{s.change}"
    return if @gone[s.who.id]
    unless %i[time night same].include?(s.change)
      return @old[name]["the change couldn't be made"] += 1 unless s.change == :phone ? s.press.call(s.answer.body).ok? : send("behind_#{s.change}", s.about)
    end
    drain
    fresh = s.read.call
    now_says = fresh.ok? ? s.says.call(fresh.body) : nil
    before, late = what_is, booked.to_h { [ _1.id, now > free_until(_1) ] }
    answer = s.press.call(s.answer.body)
    drain
    did = what_changed(before)
    note_late(s, before, late)
    @old[name][verdict(s, answer, now_says, fresh, did)] += 1
  end

  def verdict(s, answer, now_says, fresh, did)
    was, is = plain(s.said), plain(now_says.to_a)
    is = [ "refused: #{fresh.code}" ] unless now_says
    if did.empty?
      return "nothing done#{" (#{answer.code})" unless answer.ok?}" unless s.said == now_says && answer.code == "shown_changed"

      told_once(s, "same", "is still right (#{was.first(3)}), and the press was refused")
      return "refused, and nothing had changed"
    end
    if (broken = broken_promise(was, did)) && (was == is || s.kind == :price_sheet)
      told_once(s, "words", "said #{was.first(4)}, and the press did #{broken}")
      return "did something else, although a screen opened now says the same"
    end
    return "did what it said" if was == is || less?(s, was, is)

    differs = differs(was - is, is - was)
    told_once(s, differs, "said #{(was - is).first(4)}, by now it is #{(is - was).first(4)}, and the press did #{did.first(5)}")
    "did something else: #{differs}"
  end

  # What comes back when nobody is charged, a hold or credit, costs nobody anything. A hold made today instead of next week is the same money.
  BACK = /(S\$[\d,.]+ hold on the card is released|[\d.]+ (h|min)( \d+ min)? of credit goes back to [^.;]+ credits|nothing is taken from the card)/i
  LET_GO = /[ ;]+(the )?#{BACK}\.?| Your S\$[\d,.]+ held on your card is let go\.| The S\$[\d,.]+ held on your card is let go\.| Your [^.]+ of credit comes back[^.]*\./i
  # Within 6 days of the first lesson its price is held at once, as "6 days before it" said.
  HELD_NOW = /S\$[\d,.]+ for the first lesson is held on your card when you accept\. Each later/
  HELD = /\A(Nothing is taken now\. )?We hold (S\$[\d,.]+) on your card for each student .*/
  def plain(said)
    said.grep_v(/\AYou add a card next/).map { _1.gsub(LET_GO, "").chomp(".").sub(HELD, 'At most \2 for each student').sub("is held on your card, not taken", "is paid by card")
                                                       .sub(/\AYou're on holiday on (.*), so that week/, '\1 is taken, so that week')
                                                       .sub("on lessons you've booked or asked for", "on lessons you've booked").sub(HELD_NOW, "Each")
                                                       .sub("is held on your card 6 days before the lesson", "is held on your card when you accept")
                                                       .sub(/Nobody has joined yet|Its (\d+ )?students? (is|are) told, and nobody is charged/, "nobody pays") }
  end

  # Nothing that the screen didn't say: a holiday or "all lessons" that finds one gone, or credit that lasts a day longer because it is past midnight.
  def less?(s, was, is)
    return true if %i[holiday coach_holiday coach_student_holiday].include?(s.kind) && (is - was).all?(/\ANothing is booked|\ANo lessons|start(s)? again/)
    return true if s.kind == :cancel_all && (is - was).empty?
    # A weekly lesson that began since (broken_promise looks whether it kept its price), or that ended.
    return true if s.kind == :price_sheet && [ was - is, is - was ].map { |lines| lines.map { _1[/.+? S\$/] } }.reduce(:&).empty?
    # The students left, so cancelling the class costs the coach nothing.
    return true if s.kind == :coach_class_cancel && [ was - is, is - was ] == [ [ "Students have joined" ], [ "Nobody has joined" ] ]
    # A lesson of their own at the same time is gone or was moved there, or the class on a day they are away.
    return true if s.kind == :class_join && [ was, is ].map { |lines| lines.map { _1.sub(/(\A|\.? )(This class overlaps with|(You're|\S+ is) away on) .*/, "").chomp(".") } - [ "" ] }.uniq.one?
    # A place opened, so joining the waiting list gives it at once (GroupClasses::JoinWaitingList): when, where and price
    # are as shown. The page has no waiting list then, so only those are read (screen_class_join).
    return true if s.kind == :class_wait && (is - was).empty?

    more = [ was - is, is - was ]
    s.kind == :package && more.all? { |x| x.size == 1 && x.first.start_with?("Use it by") } && more.map { Date.parse(_1.first[/: (.+)/, 1]) }.then { |old, new| new >= old }
  end

  # What the press did that the screen's own sentences deny.
  def broken_promise(said, did)
    return if %i[class_leave late_choice withdraw].include?(@screen.kind)
    return did.grep(/\Aclass_price/).first if @screen.kind == :class_terms
    return did.grep(/\Aweek_price/).find { |x| @screen.answer.body["series"].none? { x.include?(_1["id"]) } } if @screen.kind == :price_sheet

    return (did.grep(/\Aweek skipped/).first if said.grep(/\ANo lesson/).none?) if @screen.kind == :accept_weekly_move

    charged = said.any? { _1.gsub(/(Nothing is|Nobody is|nobody is|isn't|aren't) charged/, "").match?(/charged|you pay|You pay|credit/) }

    [ (did.grep(/\Acharged_late student/).first unless charged), (did.grep(/\Apoint/).first if said.none?(/penalty point|points/)) ].compact.presence
  end

  def differs(was, is)
    all = (was + is).join(" ")
    { "a penalty point" => /You get .* penalty point/, "the last day of the credit" => /Use it by/, "the card" => /Paying with/, "what is free" => /Free to cancel|cancellation window/, "the cost" => /charged|S\$/,
      "the place or court" => /Place:|Court:|class is at/ }.find { |_, words| all.match?(words) }&.first || "which lesson, or its day"
  end

  # The first of each is enough to read; the end counts them all.
  def told_once(s, key, what)
    return if (@old_told ||= {})[[ s.kind, key ]]

    @old_told[[ s.kind, key ]] = true
    wrong!("OLD SCREEN #{s.kind} (#{key}), after #{s.change}: #{s.who.name} pressed at #{Copy.day_time(now)}. The screen #{what}")
  end

  # What a press can change, before and after.
  def what_is
    { lesson: Lesson.all.to_h { [ _1.id, [ _1.status, _1.starts_at, _1.rate_cents, _1.location_name, _1.court_booker, _1.cancellation_window_hours ] ] },
      point: PenaltyPoint.pluck(:id, :reason).to_h, package: PackagePurchase.where(status: "paid").pluck(:id, :charged_cents).to_h,
      credit: CreditBatch.pluck(:id, :expires_on).to_h, place: GroupClassPlace.pluck(:id, :status, :group_class_id).to_h { [ _1, [ _2, _3 ] ] },
      in_line: GroupClassWait.pluck(:id, :status).to_h, holiday: CoachHoliday.pluck(:id, :starts_on).to_h, student_holiday: StudentHoliday.pluck(:id, :starts_on).to_h,
      class: GroupClass.pluck(:id, :status).to_h, class_price: GroupClassSeries.pluck(:id, :rates, :next_rates).to_h { [ _1, [ _2.to_json, _3.to_json ] ] },
      week_price: RecurringSeries.pluck(:id, :rate_cents, :next_rate_cents).to_h { |id, *cents| [ id, [ id, *cents ] ] }, offer: Package.pluck(:id, :price_cents).to_h,
      others_pay: GroupClassPlace.where.not(still_counts: nil).pluck(:id, :still_counts).to_h, week: SeriesWeek.pluck(:id, :status).to_h, asked_to_move: RescheduleRequest.pluck(:id, :status).to_h, withdrawal: Withdrawal.pluck(:id, :amount_cents).to_h,
      charged_late: Cancellation.where(inside_window: true, waived_at: nil).pluck(:lesson_id, :reason).to_h }
  end

  def what_changed(before)
    what_is.flat_map { |kind, rows| (rows.to_a - before[kind].to_a).map { |_, v| "#{kind} #{Array(v).map { |x| x.respond_to?(:in_time_zone) && !x.is_a?(String) ? x.in_time_zone.strftime('%a %-d %b %H:%M') : x }.join(' ')}" } +
                                      (before[kind].keys - rows.keys).map { "#{kind} gone" } }
  end

  # The books at the end know who cancelled late by when they pressed (Acts#student_cancels).
  def note_late(s, before, late)
    return unless %i[cancel cancel_all coach_cancel coach_cancel_mine coach_cancel_all holiday].include?(s.kind)

    off = Lesson.where(id: before[:lesson].select { |_, (status)| status == "confirmed" }.keys, status: "cancelled").pluck(:id)
    off.each { @facts[:late][_1] = s.kind != :coach_cancel_mine && late[_1] }
  end

  def report
    super
    met = @old.sort.to_h
    met.each { |name, ends| puts "OLD #{name}: #{ends.map { |how, n| "#{n} x #{how}" }.join(', ')}" }
    never = meets.flat_map { |kind, changes| changes.map { "#{kind}, #{_1}" } }.reject { |name| met[name]&.keys&.any? { _1 != "the change couldn't be made" } }
    puts "OLD never met: #{never.join('; ')}" if never.any?
  end

  # --- what is on the screen, and the press ---------------------------------------------------------------------------

  RENEWS = /With "Renew automatically" on, .+? credit\. ?/
  def shown(part) = part.to_h.select { |k, _| k.start_with?("shown", "seen_") }.compact
  def soon = now + 20.minutes..now + 9.hours

  # A lesson for this change: one whose time is nearly over, or one that is days away. over: when its time is over.
  def lesson_for(change, rel = booked, &over)
    over ||= ->(l) { free_until(l) }
    fits = rel.to_a.select { |l| payer_of(l) && !@gone[l.payer_id] && !@gone[coach_of(l).user_id] && (change == :time ? soon.cover?(over[l]) && l.starts_at > over[l] + 20.minutes : l.starts_at > now + 80.hours) }
    fits = fits.select { other_parent(_1) } if change == :parent
    pick(fits)
  end

  def other_parent(l) = @by_id[GuardianLink.where(learner_id: l.learner_id).where.not(parent_id: l.payer_id).pick(:parent_id)]
  def day_before(l) = l.starts_at - 24.hours
  def on_its_day(l) = Copy.day_time(l.reload.starts_at)

  def screen_cancel(change, scope: "this_lesson", rel: booked)
    l = lesson_for(change, rel) or return
    path = "student/lessons/#{l.id}/cancel"
    { who: payer_of(l), about: l, over: free_until(l), read: -> { call(:get, payer_of(l), path, { scope: scope }) },
      says: ->(b) { [ b["question"], *b["intro_lines"], *b["lines"].map { "#{_1['when']}: #{_1['cost']}" } ].compact },
      press: ->(b) { call(:post, payer_of(l), path, { scope: scope }.merge(shown(b)), note: "OLD") } }
  end

  def weekly = booked.where.not(recurring_series_id: nil)
  def screen_cancel_all(change) = screen_cancel(change, scope: "all_later", rel: weekly)

  def screen_coach_cancel(change, reason: "student_asked", scope: "this_lesson", rel: booked, over: method(:free_until))
    l = lesson_for(change, rel, &over) or return
    asked = { reason: reason, scope: scope }
    { who: coach_user(coach_of(l)), about: l, over: over.call(l), read: -> { call(:get, coach_user(coach_of(l)), "coach/lessons/#{l.id}/cancellation_preview", asked) },
      says: ->(b) { [ on_its_day(l), "#{b['lessons_count']} lessons", *b["outcome"] ] },
      press: ->(b) { call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/cancellation", asked.merge(shown(b)), note: "OLD") } }
  end

  def screen_coach_cancel_mine(change) = screen_coach_cancel(change, reason: "other", over: method(:day_before))
  def screen_coach_cancel_all(change) = screen_coach_cancel(change, scope: "all_later", rel: weekly)

  def screen_skip_week(change)
    l = lesson_for(change, weekly) { day_before(_1) } or return
    date = (l.series_usual_starts_at || l.starts_at).in_time_zone.to_date.iso8601
    week = ->(b) { b.dig("series", "skip_choices").to_a.find { _1["date"] == date } }
    { who: coach_user(coach_of(l)), about: l, over: day_before(l), read: -> { call(:get, coach_user(coach_of(l)), "coach/lessons/#{l.id}") },
      says: ->(b) { week[b]&.then { |w| [ w["label"], w["penalty_line"], on_its_day(l) ].compact } }, # it names the day, and the lesson can have moved within it
      press: ->(b) { call(:post, coach_user(coach_of(l)), "coach/series/#{l.recurring_series_id}/skipped_weeks", { dates: [ date ], shown: (week[b]["shown"] && [ week[b]["shown"] ]) }.compact, note: "OLD") } }
  end

  # The coach asks for another time, and the student or parent says yes later. time: by then the new time can't be cancelled free.
  def screen_accept_move(change)
    l = lesson_for(:same) or return
    window = coach_of(l).cancellation_window_hours.hours
    from, days = change == :time ? [ window + 30.minutes, 2 ] : [ 80.hours, 10 ]
    at = Array.new(12) { free_time(coach_of(l), l.duration_minutes, from: from, days: days) }.compact.find { change != :time || soon.cover?(_1 - window) } or return
    accept_move(l, at, "this_lesson", about: l, over: at - window)
  end

  # The weekly lesson goes to the next day. away: the coach takes the second of the new days off.
  def screen_accept_weekly_move(_change)
    l = lesson_for(:same, weekly) or return
    at = l.starts_at + 1.day
    accept_move(l, at, "all_later", about: Asked.new(l.id, coach_of(l), at + 1.week, at + 1.week + l.duration_minutes.minutes, l.payer_id))
  end

  def accept_move(l, at, scope, about:, over: nil)
    return unless call(:post, coach_user(coach_of(l)), "coach/lessons/#{l.id}/reschedule_requests", { starts_at: iso(at), scope: scope }).ok?

    drain
    s = payer_of(l)
    { who: s, about: about, over: over, read: -> { call(:get, s, "student/lessons/#{l.id}") }, says: ->(b) { b["coach_request"]&.then { [ _1["title"], *_1["lines"], *_1["choices"].pluck("label") ] } },
      press: ->(b) { b["coach_request"].then { |q| call(:post, s, "student/lessons/#{l.id}/requests/#{q['id']}/accept", { starts_at: q["choices"].first["starts_at"] }.merge(shown(q["choices"].first)), note: "OLD") } } }
  end

  def screen_move(change)
    l = lesson_for(change) or return
    at = free_time(coach_of(l), l.duration_minutes, from: 60.hours, days: 12) or return
    { who: payer_of(l), about: l, over: free_until(l), read: -> { call(:get, payer_of(l), "student/lessons/#{l.id}/move") }, says: ->(b) { [ on_its_day(l) ] if b["title"] }, # of a weekly lesson it first asks what to move
      press: ->(b) { call(:post, payer_of(l), "student/lessons/#{l.id}/move", { times: [ iso(at) ], scope: "this_lesson" }.merge(shown(b)), note: "OLD") } }
  end

  # Two days around a lesson. The days are what more and moved are about.
  def days_of(l) = l.starts_at.in_time_zone.to_date.then { { starts_on: _1.iso8601, ends_on: (_1 + 1).iso8601 } }
  def lines(b) = [ b["warning"], *b["lines"].map { "#{_1['title']}: #{_1['detail']}" }, b["nothing_line"], *b["resume_lines"] ].compact

  def screen_holiday(change, l = lesson_for(change))
    return unless l

    s = payer_of(l)
    asked = days_of(l).merge(learner_ids: [ l.learner_id ])
    { who: s, about: l, over: free_until(l), read: -> { call(:get, s, "student/holidays/preview", asked) }, says: method(:lines),
      press: ->(b) { call(:post, s, "student/holidays", asked.merge(shown(b)), note: "OLD") } }
  end

  def screen_holiday_off(_change)
    h = someone(StudentHoliday.where("starts_on > ?", now.to_date + 1).order(:created_at, :id)) or return
    s = @by_id[h.set_by_id] or return
    return if s.roles.include?("coach")

    { who: s, about: h, read: -> { call(:get, s, "student/holidays/#{h.id}/change_preview") }, says: method(:lines),
      press: ->(b) { call(:delete, s, "student/holidays/#{h.id}", shown(b), note: "OLD") } }
  end

  def coach_lines(b)
    [ b["warning"], *b["lessons"].to_a.map { |x| "#{x.dig('lesson', 'starts_at')} #{x.dig('lesson', 'learner_name')}: #{x['outcome'].join(' ')}" },
      *b["classes"].to_a.map { |x| "#{x['starts_at']} #{x['title']}: #{x['outcome']}" }, b.dig("requests", "line"), *b["what_happens"] ].compact
  end

  def screen_coach_holiday(change, l = lesson_for(change) { day_before(_1) })
    return unless l

    c, asked = coach_user(coach_of(l)), days_of(l)
    { who: c, about: l, over: day_before(l), read: -> { call(:get, c, "coach/holidays/preview", asked) }, says: method(:coach_lines),
      press: ->(b) { call(:post, c, "coach/holidays", asked.merge(shown(b)), note: "OLD") } }
  end

  def screen_coach_holiday_off(_change)
    h = someone(CoachHoliday.where("starts_on > ?", now.to_date + 1).where(coach_profile: live_coaches).order(:created_at, :id)) or return
    c = coach_user(coach_of(h))
    { who: c, about: h, read: -> { call(:get, c, "coach/holidays/#{h.id}/change_preview") }, says: ->(b) { b.except("starts_on", "ends_on", "set_at").select { |k, v| v.present? && !k.start_with?("shown", "seen_") }.map { |k, v| "#{k}: #{v.to_json}" } },
      press: ->(b) { call(:delete, c, "coach/holidays/#{h.id}", shown(b), note: "OLD") } }
  end

  def screen_coach_student_holiday(change)
    l = lesson_for(change) or return
    c, asked = coach_user(coach_of(l)), days_of(l).merge(learner_id: l.learner_id)
    { who: c, about: l, over: free_until(l), read: -> { call(:get, c, "coach/student_holidays/preview", asked) }, says: ->(b) { lines(b) + [ b["waive"]&.to_json ].compact },
      press: ->(b) { call(:post, c, "coach/student_holidays", asked.merge(shown(b)), note: "OLD") } }
  end

  # --- classes ---

  CLASS_ROWS = [ "When", "Next class", "Length", "Place", "Price" ].freeze
  def class_rows(b) = b["rows"].select { CLASS_ROWS.include?(_1["label"]) }.map { "#{_1['label']}: #{_1['value']}" }
  def class_says(b, step) = [ *class_rows(b), *b["notes"].flat_map { _1["lines"] }, *b.dig(step, "lines") ]

  def class_for(change, full:)
    rel = open_classes.where("starts_at > ?", now + 80.hours).where(coach_profile: live_coaches)
    rel = rel.where.not(group_class_series_id: nil) if %i[dearer place].include?(change)
    pick(rel.to_a.select { |c| (c.places.confirmed.count >= c.capacity) == full })
  end

  def screen_class_join(change, step: "join")
    c = class_for(change, full: step == "wait") or return
    s = pick(live_students.select { |x| card?(x) && c.places.where(payer: x).none? }) or return
    # Its code is of the week that comes; this is about the class it shows.
    { who: s, about: c, read: -> { call(:get, s, "student/group_classes/#{c.shared_code}") }, says: ->(b) { b[step] || step == "join" ? (class_says(b, step) if b[step] && !b.dig(step, "blocked")) : (class_rows(b) if b["join"]) },
      press: ->(b) { call(:post, s, "student/group_classes/#{c.shared_code}/#{step}", group_params(s).merge({ one_week_class: b.dig(step, "one_week_class"), way: ("automatic" if step == "wait") }.compact).merge(shown(b)).merge(shown(b[step])), note: "OLD") } }
  end
  def screen_class_wait(change) = screen_class_join(change, step: "wait")

  def screen_class_leave(change)
    fits = GroupClassPlace.confirmed.joins(:group_class).where(group_classes: { status: "open", coach_profile_id: live_coaches.map(&:id) }).where("group_classes.starts_at > ?", now).order("group_class_places.created_at", :id).to_a
    fits = fits.select { |p| change == :time ? soon.cover?(p.group_class.cancellation_window_closes_at) && p.group_class.starts_at > now + 10.hours : p.group_class.starts_at > now + 80.hours }
    p = pick(fits) or return
    s, c = @by_id[p.payer_id], p.group_class
    mine = ->(b) { b["learners"].to_a.find { _1["id"] == p.learner_id } }
    { who: s, about: c, over: c.cancellation_window_closes_at, read: -> { call(:get, s, "student/group_classes/#{c.id}") },
      says: ->(b) { mine[b]&.then { |m| [ c.reload.starts_at.in_time_zone.to_s, *[ m["cost"], m["line"] ].join(" ").squish.sub(/just this class is free\. The entire series isn't: .*?\. /, "You aren't charged for cancelling. ").sub("Cancelling You", "You") ] } },
      press: ->(b) { call(:post, s, "student/group_classes/#{c.id}/leave", { learner_id: p.learner_id, scope: "this_class" }.merge(shown(mine[b]["choices"].find { _1["scope"] == "this_class" })), note: "OLD") } }
  end

  def screen_coach_class_cancel(change)
    fits = open_classes.where(coach_profile: live_coaches).to_a.select { |x| change == :time ? soon.cover?(day_before(x)) && x.places.confirmed.any? : x.starts_at > now + 80.hours && x.places.confirmed.none? == (change == :joined) }
    c = pick(fits) or return
    u = coach_user(coach_of(c))
    choice = ->(b) { b.dig("group_class", "cancel_choices").to_a.find { _1["scope"] == "this_class" } }
    reason = ->(b) { choice[b]["reasons"].to_a.find { _1["reason"] == "other" } }
    { who: u, about: c, over: day_before(c), read: -> { call(:get, u, "coach/group_classes/#{c.id}") },
      says: ->(b) { choice[b] && [ choice[b]["label"], b.dig("group_class", "joined").to_i.zero? ? "Nobody has joined" : "Students have joined", reason[b]&.dig("penalty_line") ].compact },
      press: ->(b) { call(:post, u, "coach/group_classes/#{c.id}/cancel", { scope: "this_class", reason: reason[b]&.dig("reason") }.compact.merge(shown(choice[b])).merge(shown(reason[b])), note: "OLD") } }
  end

  # What the others pay when a student cancelled late: the coach picks one of two prices. Hardly anybody cancels late in a
  # month, so a student does it first.
  def screen_late_choice(_change)
    fits = GroupClassPlace.confirmed.where(monthly: false).joins(:group_class).where(group_classes: { status: "open", coach_profile_id: live_coaches.map(&:id) }).where("group_classes.starts_at > ?", now + 7.hours)
                          .order("group_class_places.created_at", :id).to_a.select { |x| x.group_class.places.confirmed.count.between?(2, x.group_class.capacity - 1) && GroupClasses::LateCancel.late?(x, now: now) }
    p = pick(fits) or return
    c = p.group_class
    return unless call(:post, @by_id[p.payer_id], "student/group_classes/#{c.id}/leave", { learner_id: p.learner_id, scope: "this_class" }).ok?

    drain
    u = coach_user(coach_of(c))
    asked = ->(b) { b.dig("group_class", "late_cancels").to_a.find { _1["id"] == p.id && _1["question"] } }
    { who: u, about: c, read: -> { call(:get, u, "coach/group_classes/#{c.id}") }, says: ->(b) { asked[b]&.then { |q| [ q["question"], *q["choices"].pluck("label") ] } },
      press: ->(b) { call(:post, u, "coach/group_classes/#{c.id}/late_cancels/#{p.id}", { counts: false }.merge(shown(asked[b])), note: "OLD") } }
  end

  # The coach changes only the place. What the other phone did to the price stays. An app from before S706 sends every field of the screen.
  def screen_class_terms(_change)
    c = pick(open_classes.where(coach_profile: live_coaches).where.not(group_class_series_id: nil).where("starts_at > ?", now + 80.hours).to_a) or return
    u, place = coach_user(coach_of(c)), pick(@places)
    { who: u, about: c, read: -> { call(:get, u, "coach/group_classes/#{c.id}") }, says: ->(b) { [ "Another place, and nothing else" ] if b.dig("group_class", "change_terms") },
      press: lambda { |b|
        t = b.dig("group_class", "change_terms")
        call(:patch, u, "coach/group_classes/#{c.id}/terms", { rates: t["rates"].map { _1.slice("students", "hourly_rate_cents") }, place_id: place.id, location_name: place.address.split(",").first,
                                                               starts_on: t["starts_on"] || t["earliest_on"], changed: %w[place] }, note: "OLD")
      } }
  end

  # --- links, packages, booking, money out ---

  # A lesson that isn't there yet.
  Asked = Struct.new(:id, :coach, :starts_at, :ends_at, :payer_id)

  def screen_link(_change)
    s, coach = pair
    return unless s && (p = new_lesson_params(coach, s, from: 80.hours))

    add_card(s) unless card?(s)
    had = LessonLink.ids
    return unless call(:post, coach_user(coach), "coach/lesson_links", p).ok?

    drain
    link = LessonLink.where.not(id: had).first or return
    path = "student/lesson_links/#{link.display_code}"
    { who: s, about: link.first_lesson, read: -> { call(:get, s, path) },
      says: ->(b) { [ b["when"], *b["lines"], *b["rows"].map { "#{_1['label']}: #{_1['value']}" }, b["payment_line"] ].compact if b["state"] == "waiting" && !b.dig("accept", "blocked") },
      press: ->(b) { call(:post, s, "#{path}/accept", { learner_name: s.name }.merge(shown(b)).merge(shown(b["accept"])), note: "OLD") } }
  end

  def dearest_sport(coach) = coach.coach_sports.reload.order(:hourly_rate_cents).last

  # "Change your rate", for all weekly lessons.
  def screen_price_sheet(_change)
    coach = pick(live_coaches) or return
    sport, u = dearest_sport(coach), coach_user(coach)
    path, rate = "coach/sports/#{sport.id}", { hourly_rate_cents: sport.hourly_rate_cents + 1000 }
    { who: u, about: Asked.new(sport.id, coach, nil, nil, nil), read: -> { call(:get, u, "#{path}/price_change", rate) },
      says: ->(b) { b["series"].map { |x| x.values_at("student", "when", "rate_label", "line", "planned_line").compact.join(" ") }.presence },
      press: ->(b) { call(:put, u, path, rate.merge(applies_to: "all_series", starts_on: b["rises_from_on"]).merge(shown(b)), note: "OLD") } }
  end

  # A new package with a percentage off the rate.
  def screen_package_form(_change)
    coach = pick(live_coaches) or return
    u, form = coach_user(coach), { sport_id: dearest_sport(coach).sport_id, hours: 5, discount_percent: 10, expiry_weeks: 26, payout: "per_lesson" }
    { who: u, about: Asked.new(coach.id, coach, nil, nil, nil), read: -> { call(:get, u, "coach/packages/preview", form) }, says: ->(b) { [ b["price_line"] ] if b["price_line"] },
      press: ->(b) { call(:post, u, "coach/packages", form.merge(shown(b)), note: "OLD") } }
  end

  # A weekly lesson link that the coach is about to send. away: a holiday in its second week.
  def screen_new_lesson(_change)
    s, coach = pair
    return unless s && (p = new_lesson_params(coach, s, repeats: true, from: 80.hours))

    p[:sport_id] = dearest_sport(coach).sport_id
    u, second = coach_user(coach), Time.zone.parse(p[:starts_at]) + 1.week
    { who: u, about: Asked.new(second.to_i, coach, second, second + 1.hour, s.id), read: -> { call(:get, u, "coach/lesson_links/check", p) },
      says: ->(b) { [ b["price_line"], b["price"].to_s, *b["warnings"], b["ends_on"]&.then { "The last is on #{_1}" } ].compact if b["refusal"].nil? },
      press: ->(b) { call(:post, u, "coach/lesson_links", p.merge(shown(b)), note: "OLD") } }
  end

  # With "Renew automatically" on in half of them. booked: lessons booked meanwhile use all of its credit, so that it renews at once.
  def screen_package(change)
    hours, renews = change == :booked ? [ 2, true ] : [ 4, chance(0.5) ]
    s = pick(live_students) or return
    coach = favourite_coach(s)
    return if @gone[coach.user_id]

    add_card(s) unless card?(s)
    # A package that nobody else's screen is about: what is changed here is its own.
    pack = Package.create!(coach_profile: coach, sport: @tennis, hours: hours, price_cents: coach.coach_sports.minimum(:hourly_rate_cents) * hours - 100, payout: "per_lesson", expiry_weeks: 26)
    code = call(:post, s, "student/coaches/#{coach.slug}/packages/#{pack.id}/pick")["code"] or return
    path = "student/package_links/#{code}"
    { who: s, about: pack, read: -> { call(:get, s, path) },
      says: ->(b) { [ b["title"], *b["rows"].map { "#{_1['label']}: #{_1['value']}" }, renews ? b["buy"]["payment_line"] : b["buy"]["payment_line"].to_s.sub(RENEWS, ""), b["buy"]["paying_with"] ].compact if b["buy"] && !b.dig("buy", "blocked") },
      press: ->(b) { call(:post, s, "#{path}/buy", { auto_renew: renews, latest_purchase: b.dig("buy", "latest_purchase") }.compact.merge(shown(b)).merge(shown(b["buy"])), note: "OLD") } }
  end

  def screen_book(change)
    s = pick(live_students) or return
    coach = favourite_coach(s)
    return if @gone[coach.user_id]

    add_card(s) unless card?(s)
    at = free_time(coach, 60, from: 90.hours, days: 8) or return
    asked = { times: [ iso(at) ], length: 60, repeat: false, sport_id: coach.coach_sports.order(:hourly_rate_cents).last.sport_id, learner_id: (learner(s).id if s.roles.include?("parent")) }.compact
    { who: s, about: Asked.new(at.to_i, coach, at, at + 1.hour, s.id), read: -> { call(:get, s, "student/coaches/#{coach.slug}/booking/details", asked) },
      says: ->(b) { [ *b.values_at("money_line", "title", "weather_line", "card_line"), (b["line"] unless b["shown_cents"].to_i.zero?) ].compact if b["title"] }, # credit that pays for all of it is hours, whatever they cost
      press: ->(b) { call(:post, s, "student/coaches/#{coach.slug}/booking", asked.merge(court_booker: "coach").merge(shown(b)), note: "OLD") } }
  end

  def screen_accept_booking(_change)
    l = someone(lessons.where(status: "waiting_for_coach", recurring_series_id: nil, coach_profile: live_coaches).where("starts_at > ?", now + 12.hours)) or return
    u = coach_user(coach_of(l))
    row = ->(b) { b["requests"].to_a.find { _1.to_json.include?(l.id) } }
    { who: u, about: l, read: -> { call(:get, u, "coach/requests") }, says: ->(b) { row[b]&.then { |r| [ on_its_day(l), r.slice("price_cents", "place_line", "location_name", "duration_minutes").to_json ] } },
      press: ->(b) { call(:post, u, "coach/bookings/#{l.id}/accept", shown(row[b]), note: "OLD") } }
  end

  # A withdrawal takes everything that is available by then, also when the screen said another sum (docs/requirements.md, "The Wallet tab").
  def screen_withdraw(_change)
    c = pick(live_coaches.select { Coach::Wallet.available_cents(_1, now) > 5000 }) or return
    u = coach_user(c)
    { who: u, about: c, read: -> { call(:get, u, "coach/wallet") }, says: ->(b) { [ "Withdraw what is available" ] if b["withdraw"] },
      press: ->(b) { call(:post, u, "coach/withdrawals", shown(b).merge(shown(b["withdraw"])), note: "OLD") } }
  end

  # --- what changes meanwhile. Each says whether it did -----------------------------------------------------------------

  def coach_for(about) = about.is_a?(Asked) ? about.coach : coach_of(about)

  # The other side agrees to another time.
  def behind_moved(l)
    at = free_time(coach_of(l), l.duration_minutes, from: 30.hours, days: 14) or return
    was = l.reload.starts_at
    call(:post, payer_of(l), "student/lessons/#{l.id}/move", { times: [ iso(at) ], scope: "this_lesson" }, note: "BEHIND")
    drain
    q = RescheduleRequest.where(lesson: l, status: "waiting").order(:created_at).last
    call(:post, coach_user(coach_of(l)), "coach/reschedule_requests/#{q.id}/accept", { starts_at: iso(at) }, note: "BEHIND") if q
    l.reload.starts_at != was
  end

  def behind_gone(x)
    return call(:post, coach_user(coach_of(x)), "coach/group_classes/#{x.id}/cancel", { scope: "this_class", reason: ("other" if x.places.confirmed.any?) }.compact, note: "BEHIND").ok? if x.is_a?(GroupClass)
    return call(:post, payer_of(x), "student/lessons/#{x.id}/take_back", note: "BEHIND").ok? if x.reload.status == "waiting_for_coach"

    # A link not accepted yet takes no reason.
    call(:post, coach_user(coach_of(x)), "coach/lessons/#{x.id}/cancellation", x.status == "waiting_for_student" ? {} : { reason: "other", scope: "this_lesson" }, note: "BEHIND").ok?.tap { @facts[:late][x.id] = false if _1 }
  end

  def behind_parent(l)
    late = now > free_until(l.reload) # moved since the screen was opened
    call(:post, other_parent(l), "student/lessons/#{l.id}/cancel", { scope: "this_lesson" }, note: "BEHIND").ok?.tap { @facts[:late][l.id] = late if _1 }
  end

  def behind_cheaper(l)
    cents = l.reload.rate_cents - 700
    cents >= 500 && call(:put, coach_user(coach_of(l)), "coach/lessons/#{l.id}", { hourly_rate_cents: cents }, note: "BEHIND").ok?.tap { @facts[:lowered][l.id] = cents if _1 }
  end

  # Another lesson of the same student with the same coach, on the same days.
  def behind_more(l)
    day = l.reload.starts_at.in_time_zone.beginning_of_day
    at = (14..41).map { day + (30 * _1).minutes }.shuffle(random: @r).find do |t|
      t > now + 2.hours && Lesson.where(status: Lesson::OPEN_STATUSES).where("coach_profile_id = ? OR learner_id = ?", l.coach_profile_id, l.learner_id).where("starts_at < ? AND ends_at > ?", t + 90.minutes, t - 30.minutes).none? &&
        GroupClass.where(coach_profile_id: l.coach_profile_id, status: "open").where("starts_at < ? AND ends_at > ?", t + 90.minutes, t - 30.minutes).none?
    end or return
    call(:post, coach_user(coach_of(l)), "coach/lessons", { student: { learner_id: l.learner_id, payer_id: l.payer_id }, starts_at: iso(at), duration_minutes: 60, repeats: false, sport_id: l.sport_id,
                                                            place_chosen_by: "coach", **coach_place, court_booker: "coach" }, note: "BEHIND").ok?
  end

  def behind_place(x)
    other = @places.reject { x.location_name.to_s.start_with?(_1.address.split(",").first) }.then { pick(_1) }
    place = { place_id: other.id, location_name: other.address.split(",").first }
    return call(:patch, coach_user(coach_of(x)), "coach/group_classes/#{x.id}/terms", place, note: "BEHIND").ok? if x.is_a?(GroupClass)

    call(:put, coach_user(coach_of(x)), "coach/lessons/#{x.id}", place, note: "BEHIND").ok?
  end

  def behind_court(l) = call(:put, coach_user(coach_of(l)), "coach/lessons/#{l.id}", { court_booker: "student" }, note: "BEHIND").ok?

  def behind_dearer(x)
    case x
    when GroupClass
      rates = x.rates.map { |size, cents| { students: size.to_i, hourly_rate_cents: cents + 3000 } }
      call(:patch, coach_user(coach_of(x)), "coach/group_classes/#{x.id}/terms", { rates: rates }, note: "BEHIND").ok?
    when Package then call(:patch, coach_user(coach_of(x)), "coach/packages/#{x.id}", { price_cents: x.price_cents + 90 }, note: "BEHIND").ok?
    else
      sport = dearest_sport(x.coach)
      call(:put, coach_user(x.coach), "coach/sports/#{sport.id}", { hourly_rate_cents: sport.hourly_rate_cents + 500, applies_to: "new_bookings" }, note: "BEHIND").ok?
    end
  end

  # The same sheet, for another rate, from another phone.
  def behind_raised(x) = call(:put, coach_user(x.coach), "coach/sports/#{x.id}", { hourly_rate_cents: dearest_sport(x.coach).hourly_rate_cents + 1700, applies_to: "all_series" }, note: "BEHIND").ok?

  # Another weekly lesson of this coach begins.
  def behind_began(x)
    s = pick(live_students.select { favourite_coach(_1) == x.coach && card?(_1) }) or return
    p = new_lesson_params(x.coach, s, repeats: true, from: 80.hours) or return
    had = LessonLink.ids
    return unless call(:post, coach_user(x.coach), "coach/lesson_links", p.merge(sport_id: dearest_sport(x.coach).sport_id), note: "BEHIND").ok?

    drain
    link = LessonLink.where.not(id: had).first or return
    call(:post, s, "student/lesson_links/#{link.display_code}/accept", { learner_name: s.name }, note: "BEHIND").ok?
  end

  def behind_shorter(pack) = call(:patch, coach_user(coach_of(pack)), "coach/packages/#{pack.id}", { expiry_weeks: 4 }, note: "BEHIND").ok?
  def behind_removed(pack) = call(:delete, coach_user(coach_of(pack)), "coach/packages/#{pack.id}", note: "BEHIND").ok?

  def behind_window(x)
    coach = coach_for(x)
    hours = pick([ 12, 24, 48, 72 ] - [ coach.reload.cancellation_window_hours ])
    call(:patch, coach_user(coach), "coach/settings", { cancellation_window_hours: hours }, note: "BEHIND").ok?
  end

  def behind_away(x)
    day = x.starts_at.in_time_zone.to_date.iso8601
    call(:post, coach_user(coach_for(x)), "coach/holidays", { starts_on: day, ends_on: day }, note: "BEHIND").ok?
  end

  def behind_taken(asked)
    l = Lesson.new(coach_profile: asked.coach)
    s = pick(live_students.reject { _1.id == asked.payer_id || favourite_coach(_1) != l.coach_profile }) || pick(live_students.reject { _1.id == asked.payer_id })
    CoachStudent.join!(asked.coach, payer: s, learner: learner(s), on: now.to_date)
    call(:post, coach_user(asked.coach), "coach/lessons", { student: { learner_id: learner(s).id, payer_id: s.id }, starts_at: iso(asked.starts_at), duration_minutes: 60, repeats: false, sport_id: asked.coach.coach_sports.first.sport_id,
                                                            place_chosen_by: "coach", **coach_place, court_booker: "coach" }, note: "BEHIND").ok?
  end

  def behind_joined(c)
    s = pick(live_students.select { card?(_1) }) or return
    fine(s)
    call(:post, s, "student/group_classes/#{c.shared_code}/join", group_params(s), note: "BEHIND").ok?
  end

  # Lessons on the card, booked by the one who has the package open, and accepted.
  def behind_booked(pack)
    s, coach = @screen.who, coach_of(pack)
    Array.new(2) do
      p = book_params(s, coach, repeat: false) or next
      at = free_time(coach, 120, from: 30.hours) or next
      next unless call(:post, s, "student/coaches/#{coach.slug}/booking", p.merge(sport_id: pack.sport_id, times: [ iso(at) ], length: 120), note: "BEHIND").ok?

      l = Lesson.where(payer_id: s.id, status: "waiting_for_coach").order(:created_at, :id).last
      l && call(:post, coach_user(coach), "coach/bookings/#{l.id}/accept", note: "BEHIND").ok?
    end.any?
  end

  # Another card, saved on another phone.
  def behind_card(_about)
    s = @screen.who
    was = PaymentCard.active.find_by(user_id: s.id)&.id
    add_card(s)
    card = PaymentCard.active.find_by(user_id: s.id)
    card && card.id != was && card.update_columns(last4: format("%04d", @r.rand(10_000)))
  end
end
Sim.prepend(OldScreens)
