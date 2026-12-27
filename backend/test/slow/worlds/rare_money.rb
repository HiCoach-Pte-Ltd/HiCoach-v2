# RARE_MONEY=1: what the other worlds never or hardly ever meet, certain to happen. Each story has people and a coach of its
# own, whom nobody else touches, in a town where the usual things go on. A story that isn't told to its end is a finding.
#
# - Staff gave back too much for a lesson or a place in a class, and HiCoach makes it up to the coach (M140, M265). Then the
#   bank takes the whole payment, for good or for a while.
# - A weekly lesson whose hold fails 3 times, from the start or after a week that was taught.
# - A dispute that the bank took and gave back before HiCoach heard of it, or that it never told HiCoach of.
# - Credit that staff gave more time, told again before its new last day, ending unused.
# - An account closed with credit left (M60): "Paid per lesson", "Paid upfront", and each with the coach removed before its last day.
# - Automatic renewal turned off by staff and on again (M263): packages used up before, meanwhile and after.
module RareMoney
  # day: from the start of the world, when the step may be taken. It is tried again until it answers with something.
  Story = Struct.new(:name, :steps, :told)
  OFF, ON = 12, 24

  def build_world(**)
    super
    @own, @leaving = @coaches[3], @coaches[4]
    @cast = (@students - only_trips).reject { _1.roles.include?("parent") }.last(20)
    @stories = stories
  end

  # --- nobody else touches them ---------------------------------------------------------------------------------

  def own?(coach_id) = coach_id == @own.id || coach_id == @leaving.id
  def live_students = super - @cast
  def live_coaches = super - [ @own, @leaving ]
  def favourite_coach(s) = @coaches[s.email[/\d+/].to_i % 3]
  def remove_a_coach = nil
  def pair = super.then { |s, c| [ s, c ] if s && !own?(c.id) }
  def open_classes = super.where.not(coach_profile_id: [ @own.id, @leaving.id ])

  # Every act that picks a lesson, a payment, a class or a package goes through one of these.
  def someone(rel) = pick(rel.to_a)
  def pick(list) = super(list.reject { |x| x.is_a?(ApplicationRecord) && own?(coach_id_of(x)) })

  def coach_id_of(x)
    return x.coach_profile_id if x.respond_to?(:coach_profile_id)

    about = %i[lesson group_class group_class_place paid subject card_payment package_purchase].find { x.respond_to?(_1) && x.public_send(_1) }
    about && coach_id_of(x.public_send(about))
  end

  def acts_this_tick(share)
    super
    return if @bank.down || @jobs_off

    @stories.each { |story| try(:next_step) if (@story = story).steps.any? && day >= story.steps.first[0] }
    try(:withdraw_own) if now.friday? && chance(0.1)
    try(:make_up_a_refund) if chance(0.1)
  end

  # Airwallex is never down while the story's class runs: that nobody came is only said then (seed 27121).
  def outages(at)
    super
    return unless @bank.down && GroupClass.where(coach_profile: @own, starts_at: ..at, ends_at: at..).exists?

    @bank.down = false
    note("Airwallex is back, for the story's class")
  end

  def day = (now - @start) / 1.day

  def do_next_step
    return unless @story.steps.first[1].call

    @story.steps.shift
    note("story #{@story.name}: #{@story.steps.size} steps left")
  end

  def do_withdraw_own = [ @own, @leaving ].each { |c| call(:post, coach_user(c), "coach/withdrawals") if !@gone[c.user_id] && Coach::Wallet.available_cents(c, now).positive? }

  # --- the stories ------------------------------------------------------------------------------------------------

  def stories
    one, two, three, whole, never, card, late, unheard, heard, longer, upfront_longer, closes, closes_upfront, left, left_upfront, before, meanwhile, last_hour, more_left, off_buyer = @cast
    [
      story("too much back for places in a class", [ 1, -> { a_class(one, two, three) } ], [ 1, -> { nobody_came(one, two) } ], [ 1, -> { charged_and_disagrees(one, two) } ], [ 1, -> { all_back(one, two) } ],
            [ 1, -> { makes_up(one, "20.50") } ], [ 1, -> { makes_up(two, "31") } ], [ 12, -> { bank_takes(two, "LOST") } ]),
      story("too much back for a lesson", [ 1, -> { lesson(whole, @own, from: 1.day, days: 3) } ], [ 1, -> { disagrees(whole) } ], [ 1, -> { all_back(whole) } ], [ 1, -> { makes_up(whole, "65") } ],
            [ 12, -> { bank_takes(whole, "WON") } ]),
      story("a weekly lesson never held", [ 1, -> { weekly(never, 8, declined: true) } ]),
      story("a weekly lesson held once", [ 1, -> { weekly(card, 2, declined: false) } ], [ 4, -> { charged(card) && (@bank.declines[customer(card)] = "insufficient_funds") } ]),
      story("a dispute won before HiCoach heard", [ 1, -> { lesson(late, @own, from: 1.day, days: 3) } ], [ 1, -> { charged(late) && taken_and_won(charged(late).intent_id, told: true) } ]),
      story("a dispute HiCoach was never told of", [ 1, -> { lesson(unheard, @own, from: 1.day, days: 3) } ], [ 1, -> { charged(unheard) && taken_and_won(charged(unheard).intent_id, told: false) } ]),
      story("a package's dispute won before HiCoach heard", [ 1, -> { hours(heard, @own, 3) } ], [ 3, -> { taken_and_won(pack(heard).intent_id, told: true) } ]),
      story("more time, paid per lesson", [ 1, -> { hours(longer, @own, 3) } ], [ 2, -> { lesson(longer, @own, from: 1.day, days: 3) } ], [ 20, -> { more_time(longer) } ]),
      story("more time, paid upfront", [ 1, -> { hours(upfront_longer, @own, 2) } ], [ 20, -> { more_time(upfront_longer) } ]),
      story("closed, paid per lesson", [ 1, -> { hours(closes, @own, 10) } ], [ 2, -> { lesson(closes, @own, from: 1.day, days: 3) } ], [ 7, -> { closes!(closes) } ]),
      story("closed, paid upfront", [ 1, -> { hours(closes_upfront, @own, 5) } ], [ 7, -> { closes!(closes_upfront) } ]),
      story("closed, coach removed, paid per lesson", [ 1, -> { hours(left, @leaving, 3) } ], [ 7, -> { closes!(left) } ]),
      story("closed, coach removed, paid upfront", [ 1, -> { hours(left_upfront, @leaving, 5) } ], [ 7, -> { closes!(left_upfront) } ],
            [ 18, -> { @gone[left.id] && staff("remove a coach") { Admin::CoachRemovals.remove(@leaving, reason: "Asked", by: @staff, now: now); @gone[@leaving.user_id] = :removed } } ],
            [ 18, -> { [ left, left_upfront ].all? { went_back?(pack(_1).card_refunds.sole) } } ]),
      story("the switch", [ OFF, -> { staff("renewals off") { Admin::RenewalSwitches.turn_off!(staff: @staff, now: now); @off_at = now } } ],
            [ ON, -> { staff("renewals on") { Admin::RenewalSwitches.turn_on!(staff: @staff, reason: "As before", now: now); @on_at = now } } ]),
      story("used up before", [ 1, -> { hours(before, @own, 2, renews: true) } ], [ 3, -> { lesson(before, @own, minutes: 120) } ]),
      story("used up meanwhile", [ 1, -> { hours(meanwhile, @own, 2, renews: true) } ], [ OFF + 1, -> { @off_at && lesson(meanwhile, @own, minutes: 120) } ]),
      story("its last hour used later", [ 1, -> { hours(last_hour, @own, 2, renews: true) } ], [ OFF + 1, -> { @off_at && lesson(last_hour, @own) } ], [ ON + 1, -> { @on_at && lesson(last_hour, @own) } ]),
      story("more than an hour left", [ 1, -> { hours(more_left, @own, 3, renews: true) } ], [ OFF + 1, -> { @off_at && lesson(more_left, @own) } ], [ ON + 1, -> { @on_at && lesson(more_left, @own, minutes: 120) } ]),
      story("bought meanwhile", [ OFF + 1, -> { @off_at && hours(off_buyer, @own, 2, renews: true) } ], [ ON + 1, -> { @on_at && lesson(off_buyer, @own, minutes: 120) } ])
    ]
  end

  def story(name, *steps) = Story.new(name, steps, steps.size)

  # --- what they do -----------------------------------------------------------------------------------------------

  def with_card(s) = (add_card(s) unless card?(s)) || fine(s) || card?(s)

  # A lesson link from the coach, accepted: booked, and paid with credit first. The coach's own place, so no distance charge.
  def lesson(s, coach, minutes: 60, from: 1.day, days: 6, at: free_time(coach, minutes, from: from, days: days), repeats: false)
    return unless at && with_card(s)

    CoachStudent.join!(coach, payer: s, learner: learner(s), on: now.to_date)
    links = LessonLink.ids
    a = call(:post, coach_user(coach), "coach/lesson_links", { student: { learner_id: learner(s).id, payer_id: s.id }, starts_at: iso(at), duration_minutes: minutes, repeats: repeats, court_booker: "coach",
                                                               sport_id: @tennis.id, place_chosen_by: "coach", **place("ChIJkallang03") }, note: "RARE")
    return unless a.ok?

    drain
    yield if block_given?
    accept(s, LessonLink.where.not(id: links).sole.display_code).ok?
  end

  def hours(s, coach, hours, renews: false)
    return true if pack(s)
    return unless with_card(s)

    package = Package.find_by!(coach_profile: coach, hours: hours)
    code = call(:post, s, "student/coaches/#{coach.slug}/packages/#{package.id}/pick", note: "RARE")["code"] or return
    call(:post, s, "student/package_links/#{code}/buy", { auto_renew: renews })
    pack(s)
  end

  def packs(s) = PackagePurchase.paid.where(payer: s).order(:paid_at)
  def pack(s) = packs(s).first
  def charged(s) = CardPayment.find_by(payer: s, status: "charged")
  def subject(s) = GroupClassPlace.confirmed.find_by(payer: s) || Lesson.find_by(payer: s, status: "completed")
  def disagreement(s) = subject(s)&.disagreement

  def a_class(*all)
    return true if all.all? { subject(_1) }
    return unless all.map { with_card(_1) }.all?

    @class_code ||= begin
      at = [ 3, 4, 5 ].flat_map { |d| [ 10, 12, 15, 17 ].map { |h| (now.to_date + d).in_time_zone + h.hours } }.find { free?(_1, 90) } or return
      call(:post, coach_user(@own), "coach/group_classes", { sport_id: @tennis.id, starts_at: iso(at), duration_minutes: 90, repeats: false, **place("ChIJkallang03"), capacity: 4, min_students: 2, listed: false,
        rates: (2..4).map { |n| { students: n, hourly_rate_cents: 9037 - n * 911 } } }, note: "RARE").ok? or return
      GroupClass.find_by!(coach_profile: @own).shared_code
    end
    all.each { |s| call(:post, s, "student/group_classes/#{@class_code}/join", group_params(s), note: "RARE") unless subject(s) }
    all.all? { subject(_1) }
  end

  def free?(at, minutes) = Lesson.where(coach_profile: @own, status: %w[confirmed waiting_for_student]).where("starts_at < ? AND ends_at > ?", at + minutes.minutes, at).none?

  # They say so while it runs, and the coach says at once that they are there. So everybody pays, and the two still disagree.
  def nobody_came(*who)
    c = subject(who[0]).group_class
    return wrong!("story: the class ended before anybody reported it") || true if now >= c.ends_at
    return if now < c.starts_at

    who.all? do |s|
      p = subject(s)
      call(:post, s, "student/group_classes/#{c.id}/no_show", { learner_id: p.learner_id }, note: "RARE")
      call(:post, coach_user(@own), "coach/group_classes/#{c.id}/no_show_reports/#{p.id}/decline", note: "RARE")
      p.reload.no_show_report&.status == "declined"
    end
  end

  def charged_and_disagrees(*who)
    who.all? do |s|
      p = subject(s)
      charged(s) && (p.disagreement || call(:post, s, "student/group_classes/#{p.group_class_id}/disagreements/#{p.id}", { text: "It wasn't a full class." }, note: "RARE").ok?)
    end
  end

  def disagrees(s) = charged(s) && subject(s) && call(:post, s, "student/lessons/#{subject(s).id}/disagreement", { text: "It wasn't a full lesson." }, note: "RARE").ok?

  # Staff press "Give back" the whole of it, where they meant a part.
  def all_back(*who)
    who.all? do |s|
      d = disagreement(s)
      next true if d.decided?

      choice = @bank.quietly { Disagreements::Decide.choices(d, now: now) }.map(&:last).grep(/\Arefunded/).max_by { _1[/\d+/].to_i }
      choice && staff("decide refunded") { Disagreements::Decide.new(d, choice: choice, decision: "Half of it.", by: @staff, now: now).call }
    end
  end

  # A refund the bank turned down is sent again.
  def went_back?(refund)
    staff("send a refund again") { Payments::SendRefund.again!(refund, by: @staff) } if refund.failed?
    refund.reload.done?
  end

  # Once the money has gone back.
  def makes_up(s, dollars)
    return unless went_back?(charged(s).card_refunds.sole)

    staff("make up what went back too much") { Disagreements::MakeUp.new(disagreement(s), by: @staff, now: now).call(amount: dollars, reason: "All of it by mistake.") }
  end

  # Anybody's refund that staff decided, now and then: a part of it, or all.
  def do_make_up_a_refund
    d = someone(Disagreement.where(outcome: "refunded", made_up_at: nil).order(:created_at, :id)) or return
    off = Disagreements::MakeUp.came_off([ d ])[d.subject.id].to_i
    staff("make up anybody's refund") { Disagreements::MakeUp.new(d, by: @staff, now: now).call(amount: format("%.2f", pick([ off, (off * 0.37).round ]) / 100r), reason: "By mistake.") } if off.positive?
  end

  # The bank takes the whole payment, and days later it is over.
  def bank_takes(s, ends)
    p = charged(s)
    d = @disputes.find { _1[:intent] == p.intent_id }
    unless d
      @disputes << (d = { id: "dst_rare_#{@disputes.size}", intent: p.intent_id, amount: p.charged_cents, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", over: true }) # no other act moves it
      move_dispute(d)
      @bank_took_at = now
    end
    return if now < @bank_took_at + 4.days

    move_dispute(d.merge!(status: ends))
    true
  end

  # Both happen at the bank in one moment as HiCoach sees it. told: its two messages come after that, the last one first.
  def taken_and_won(intent, told:)
    cents = @bank.book[intent].taken
    d = { id: "dst_rare_#{@disputes.size}", intent: intent, amount: cents, stage: "CHARGEBACK", status: "WON", over: true, moved: now.to_i, has: false }
    @disputes << d
    kept = @bank.messages.slice!(0..)
    %w[REQUIRES_RESPONSE WON].each { |status| @bank.dispute_moves(d[:id], intent_id: intent, stage: "CHARGEBACK", status: status, amount_cents: cents) }
    said = @bank.messages.slice!(0..)
    @bank.messages.concat(kept)
    said.reverse_each { hook(_1) } if told
    true
  end

  def weekly(s, after, declined:)
    at = (now.to_date + after).in_time_zone + pick([ 9, 11, 14, 16, 18 ]).hours
    return unless free?(at, 60)

    # The first week is too far off to be held when it is booked.
    lesson(s, @own, at: at, repeats: true) { @bank.declines[customer(s)] = "insufficient_funds" if declined }
  end

  def more_time(s)
    b = pack(s).credit_batch
    @first_end ||= {}
    @first_end[s.id] ||= b.expires_on
    staff("extend credit") { Admin::ExtendCredit.call(b, to: b.expires_on + 7, reason: "Injured", by: @staff, now: now) }
  end

  def closes!(s)
    screen = call(:get, s, "student/account_closure", { ends_credit: 1 })
    return unless screen.ok? && screen.body["confirm"]
    return unless call(:post, s, "student/account_closure", { confirm: Identity::CloseAccount::WORD, credit: screen.body.dig("confirm", "credit") }.compact, note: "RARE").ok?

    (@closed_at ||= {})[s.id] = now
    @gone[s.id] = :closed
  end

  # --- what must have come of it -----------------------------------------------------------------------------------

  def close_books
    super
    @stories.each { |story| wrong!("the story \"#{story.name}\" stopped after #{story.told - story.steps.size} of #{story.told} steps") if story.steps.any? }
    verdicts if @stories.all? { _1.steps.empty? }
  end

  # Every cent the coach has of this person.
  def coach_has(s)
    CoachEarning.where(lesson_id: Lesson.where(payer: s).select(:id)).or(CoachEarning.where(group_class_place_id: GroupClassPlace.where(payer: s).select(:id)))
                .or(CoachEarning.where(package_purchase_id: PackagePurchase.where(payer: s).select(:id))).sum(:amount_cents)
  end

  def back_from_bank(s) = @bank.book.values.select { _1.customer == customer(s) }.sum { @bank.refunded(_1.id) + _1.disputed }
  def taken_of(s) = @bank.book.values.select { _1.customer == customer(s) }.sum(&:taken)

  # taken from the card, what the student has back of it, and what the coach has in the end.
  def verdict(what, s, taken, back, coach)
    got = [ taken_of(s), back_from_bank(s), coach_has(s) ]
    puts "RARE #{what}: card #{got[0]}, back #{got[1]}, coach #{got[2]}"
    wrong!("RARE #{what} (#{s.name}): card, back and coach are #{got}, not #{[ taken, back, coach ]}") if got != [ taken, back, coach ]
  end

  def verdicts
    one, two, _, whole, never, card, late, unheard, heard, longer, upfront_longer, closes, closes_upfront, left, left_upfront, before, meanwhile, last_hour, more_left, off_buyer = @cast
    fee = fee_of(charged(whole).lesson.fee_id)
    paid = ->(s) { charged(s).charged_cents }
    verdict("place, S$20.50 made up", one, paid[one], paid[one], fee.coach(paid[one]) - paid[one] + 2050)
    # As if the right amount had gone back before the bank took the rest: the coach is out by HiCoach's fee, as after any chargeback.
    verdict("place, S$31 made up, then the bank took it all", two, paid[two], 2 * paid[two], fee.coach(paid[two]) - paid[two])
    verdict("lesson, S$65 made up, dispute won", whole, paid[whole], paid[whole], fee.coach(paid[whole]) - paid[whole] + 6500)

    [ [ never, 0 ], [ card, 1 ] ].each do |s, taught|
      why = Cancellation.joins(:lesson).where(lessons: { payer_id: s.id }).order("lessons.starts_at").pluck(:reason)
      wrong!("RARE #{s.name}'s weekly lesson: #{why}, #{Lesson.where(payer: s).pluck(:status).tally}, #{RecurringSeries.where(payer: s).pluck(:status)}") unless
        why.first(3) == %w[failed_hold] * 3 && why.drop(3).uniq == %w[series_cancelled] && Lesson.where(payer: s).pluck(:status).tally == { "completed" => taught, "cancelled" => why.size }.reject { _2.zero? } &&
        RecurringSeries.where(payer: s).pluck(:status) == %w[cancelled]
      cents = taught.zero? ? 0 : paid[s]
      verdict("weekly lesson, #{taught} taught, 3 holds failed, #{why.size - 3} later weeks went with it", s, cents, 0, fee.coach(cents))
    end

    [ late, unheard ].each { |s| verdict("dispute won, #{s == late ? 'told late' : 'never told'}", s, paid[s], 0, fee.coach(paid[s])) }
    [ late, unheard, heard ].each do |s|
      intent = (charged(s) || pack(s)).intent_id
      here = CardDispute.where(airwallex_id: @disputes.select { _1[:intent] == intent }.map { _1[:id] })
      wrong!("RARE #{s.name}'s dispute is #{here.map { [ _1.stage, _1.status ] }} here, with #{CoachEarning.where(card_dispute: here).pluck(:source, :amount_cents)}") if here.map(&:status) != %w[WON] || CoachEarning.exists?(card_dispute: here)
    end

    # All of a package's credit is over by now, so the coach has the whole share, once.
    { "package, dispute won" => heard, "credit with more time, paid per lesson" => longer, "credit with more time, paid upfront" => upfront_longer,
      "closed, paid per lesson" => closes, "closed, paid upfront" => closes_upfront }.each { |what, s| verdict(what, s, pack(s).charged_cents, 0, pack(s).coach_cents) }
    { "closed, coach removed, paid per lesson" => left, "closed, coach removed, paid upfront" => left_upfront }.each { |what, s| verdict(what, s, pack(s).charged_cents, pack(s).coach_cents, 0) }
    told_twice(longer, upfront_longer)
    @closed_at.each do |id, at|
      # A refund that fails is kept as a notice too. It reaches nobody, and staff have it on their list.
      told = Notification.where(user_id: id, created_at: at + 1.second..).where.not(kind: %w[refund_failed refund_sent])
      wrong!("RARE #{@by_id[id].name} closed and was told of #{told.pluck(:kind)}") if told.exists?
    end

    { "used up while renewals were on" => [ before, 2 ], "used up while they were off" => [ meanwhile, 1 ], "down to its last hour while they were off" => [ last_hour, 1 ],
      "more than an hour left when they were on again" => [ more_left, 2 ], "bought while they were off" => [ off_buyer, 1 ] }.each do |what, (s, times)|
      bought = packs(s).to_a
      puts "RARE #{what}: bought #{bought.size} times"
      wrong!("RARE #{what} (#{s.name}): #{bought.size} packages, not #{times}") if bought.size != times || taken_of(s) != bought.sum(&:charged_cents)
    end
    meanwhile_renewed = PackagePurchase.where.not(renewed_from_id: nil).where(created_at: @off_at..@on_at)
    wrong!("RARE renewed while renewals were off: #{meanwhile_renewed.ids}") if meanwhile_renewed.exists?
    puts "RARE #{PackagePurchase.where.not(renewed_from_id: nil).count} renewals in all, #{Disagreement.where.not(made_up_at: nil).count} refunds made up in all"
  end

  def told_twice(*who)
    who.each do |s|
      b = pack(s).credit_batch
      told = Notification.where(user_id: s.id, kind: Credits::EndsSoon::KIND).order(:created_at).map { [ _1.data["expires_on"], _1.created_at ] }
      wrong!("RARE #{s.name}: credit to #{@first_end[s.id]}, then to #{b.expires_on}, told #{told}") if told.map(&:first) != [ @first_end[s.id], b.expires_on ].map(&:iso8601) || told.last[1] > b.expires_on.in_time_zone
      ended = CoachEarning.where(package_purchase_id: pack(s).id, source: "package_credit_expired")
      wrong!("RARE #{s.name}: the coach was paid for what is left on #{ended.pluck(:created_at)}, and it ends on #{b.expires_on}") if ended.any? { _1.created_at.in_time_zone.to_date <= b.expires_on }
      wrong!("RARE #{s.name}: the coach was paid #{ended.count} times for what was left") if ended.count != (pack(s).payout == "upfront" ? 0 : 1)
    end
  end
end
Sim.prepend(RareMoney)
