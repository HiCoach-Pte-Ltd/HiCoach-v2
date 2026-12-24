# More of what the first stories didn't press: links in every state, two children, staff's buttons, people who go. Scratch only.
module More
  EXTRA = { any_link: 26, link_answer: 16, link_withdraw: 7, link_place: 4, new_student_link: 4, two_children: 7, class_full: 3, friend_wait: 5, class_report_answer: 2, class_dispute: 3,
            refund_by_hand: 14, give_back_beside_dispute: 8, extend: 5, credit_dispute: 3, cover: 14, mark_paid: 14, pay_back_again: 5 }.freeze
  EXTRA_GO = { coach_closes: 0.4, coach_removed: 0.35, student_closes: 1.2, switch_off: 2.4, switch_on: 2.0 }.freeze

  # BUTTONS=1: what staff's buttons need happens far more often, and so do late cancels, weather and no-shows in classes.
  BUTTONS = { lapse_soon: 26, disagree: 30, coach_disagree: 8, decide: 45, cover: 20, mark_paid: 26, hold_payout: 8, withdraw: 10, left_over: 8, refund_by_hand: 6, refund_again: 14,
              pay_back_again: 8, leave_late: 14, class_weather: 5, class_no_show: 6, class_cancel: 1.5, staff_length: 8, staff_move: 6, card_fine: 10, join_class: 14 }.freeze

  def acts_this_tick(share)
    super
    list = EXTRA.dup
    list.merge!(BUTTONS) if ENV["BUTTONS"]
    # UNPAID=1: holds lapse and cards are declined all the time, so that staff have debts, failed refunds and disagreements to settle.
    list.merge!(lapse_soon: 90, card_trouble: 12, card_fine: 1, disagree: 80, decide: 60, cover: 25, mark_paid: 25, refund_again: 20, refund_by_hand: 14, new_card: 0.1) if ENV["UNPAID"]
    # CLASSES=1: weather, no-shows and late cancels in the classes going on, and the coach's answers to them.
    list.merge!(class_weather: 60, class_no_show: 90, class_report_answer: 10, leave_late: 1.5, make_class: 5, join_class: 50, cover: 60, mark_paid: 60) if ENV["CLASSES"]
    # EARLY_LESSONS=1: the bank asks for approval and takes the money at once, of lessons with a distance charge, which are then called off or moved.
    list.merge!(card_asks: 25, approve: 90, cancel_late: 10, cancel: 12, coach_cancel: 22, edit_place: 10, new_card: 0.5, staff_length: 5, link_place: 25, any_link: 60, link_answer: 50) if ENV["EARLY_LESSONS"]
    # RUNOUT=1: credit runs out while a lesson is booked with it, and somebody cancels.
    list.merge!(credit_runs_out: 30, cancel_run_out: 45, buy_package: 8, confirmed_by_credit: 30) if ENV["RUNOUT"]
    list.merge!(EXTRA_GO) if ENV["GO"] == "1" && now > @start + (@days / 3).days
    list.each { |name, n| e = n * share * @scale * 2.5; (e.floor + (chance(e % 1) ? 1 : 0)).times { try(name) } }
  end

  def open_links = LessonLink.order(:created_at, :id).select { |k| l = k.first_lesson; l && l.status == "waiting_for_student" && l.ends_at > now }

  # A link that nobody answers at once; often soon, so that it runs out.
  def do_any_link
    s, coach = pair
    return unless s && (p = new_lesson_params(coach, s, from: chance(0.5) ? 1.hour : 26.hours))
    p = p.merge(place_chosen_by: "student").except(:place_id, :location_name) if chance(0.2)
    call(:post, coach_user(coach), "coach/lesson_links", p)
  end

  def do_new_student_link
    coach = pick(live_coaches) or return
    s = pick(live_students) or return
    p = new_lesson_params(coach, s, from: 3.hours) or return
    call(:post, coach_user(coach), "coach/lesson_links", p.merge(student: { name: "New #{@r.rand(1000)}", for_child: chance(0.5) }))
  end

  def do_link_answer
    k = pick(open_links) or return
    l = k.first_lesson
    s = @by_id[k.claimed_by_id || l.payer_id] || pick(live_students)
    return if @gone[s.id]
    add_card(s) unless card?(s) || chance(0.15)
    if chance(0.25) then call(:post, s, "student/lesson_links/#{k.display_code}/decline")
    else
      a = call(:post, s, "student/lesson_links/#{k.display_code}/accept", l.payer_id ? { learner_name: nil } : { learner_name: "Newkid", birth_year: 2016 })
      @tally2["link accept #{a.ok? ? 'ok' : a.code}"] += 1
    end
  end

  def do_link_withdraw
    k = pick(open_links) or return
    coach = @coach_by_id[k.coach_profile_id]
    return if @gone[coach.user_id]
    call(:post, coach_user(coach), "coach/lessons/#{k.first_lesson.id}/cancellation", { scope: "this_lesson", reason: "other" })
  end

  def do_link_place
    k = pick(open_links.select { _1.place_chosen_by == "student" }) or return
    s = @by_id[k.claimed_by_id || k.first_lesson.payer_id] or return
    return if @gone[s.id]
    t = place_params(@coach_by_id[k.coach_profile_id])
    call(:post, s, "student/lesson_links/#{k.display_code}/place", { place_ticket: t[:place_ticket] })
  end

  # Two of a family's children in one class; a second one is added by its own parent.
  def do_two_children
    c = open_classes.to_a.select { _1.capacity - _1.places.confirmed.count >= 2 }.then { pick(_1) } or return
    s = pick(live_students.select { _1.roles.include?("parent") }) or return
    add_card(s) unless card?(s)
    a = call(:post, s, "student/group_classes/#{c.shared_code}/join", { child_names: [ learner(s).name, "Sib#{s.email[/\d+/]} Tan" ], child_birth_years: [ 2015, 2017 ] }, note: "TWO CHILDREN")
    @tally2["two children in one class"] += 1 if a.ok?
  end

  # Fill one up, so that there is a waiting list.
  def do_class_full
    c = open_classes.to_a.select { _1.starts_at < now + 12.days }.max_by { _1.places.confirmed.count.fdiv(_1.capacity).then { |x| x >= 1 ? -1 : x } } or return
    (c.capacity - c.places.confirmed.count).times do
      s = pick(live_students) or break
      add_card(s) unless card?(s)
      call(:post, s, "student/group_classes/#{c.shared_code}/join", group_params(s), note: "FILL")
    end
  end
  def do_leave_late
    p = someone(GroupClassPlace.confirmed.joins(:group_class).where(group_classes: { status: "open", starts_at: now..(now + 20.hours) }).order("group_class_places.created_at", :id)) or return
    call(:post, @by_id[p.payer_id], "student/group_classes/#{p.group_class_id}/leave", { learner_id: p.learner_id, scope: "this_class" })
  end
  def do_friend_wait = do_join_line

  # CLASSES=1: soon, in the day and for one student or more, so that classes really take place.
  def do_make_class
    return super unless ENV["CLASSES"]

    coach = pick(live_coaches) or return
    at = 30.times.lazy.map { free_time(coach, 90, from: 1.day, days: 5) }.find { _1 && _1.in_time_zone.hour.between?(8, 19) } or return
    call(:post, coach_user(coach), "coach/group_classes", { sport_id: @tennis.id, starts_at: iso(at), duration_minutes: 90, repeats: chance(0.3), **coach_place, capacity: 4, min_students: 1, listed: true,
      rates: (1..4).map { |n| { students: n, hourly_rate_cents: 100 * (90 - n * 9) + n * 7 } } })
  end

  def do_class_report_answer
    r = pick(NoShowReport.where(status: "waiting").where.not(group_class_place_id: nil).to_a) or return
    pl = GroupClassPlace.find(r.group_class_place_id)
    call(:post, @by_id[pl.payer_id], "student/group_classes/#{pl.group_class_id}/no_show/take_back", { learner_id: pl.learner_id }) if chance(0.4)
  end

  def dispute_on(p)
    return if p.nil? || p.intent_id.nil? || @disputes.any? { _1[:intent] == p.intent_id } || @bank.book[p.intent_id].taken.zero?
    d = { id: "dst_#{@disputes.size}", intent: p.intent_id, amount: p.charged_cents, stage: pick(%w[RFI PRE_CHARGEBACK CHARGEBACK]), status: "REQUIRES_RESPONSE" }
    @disputes << d
    move_dispute(d)
  end
  def do_class_dispute = dispute_on(someone(CardPayment.where(status: "charged").where.not(group_class_place_id: nil).order(:created_at, :id)))
  def do_credit_dispute = dispute_on(someone(CardPayment.where(status: "charged", id: CardRefund.select(:card_payment_id)).order(:created_at, :id)))

  # A lesson the bank has taken back, that the student also disagrees about, and staff decide.
  def do_give_back_beside_dispute
    d = pick(CardDispute.where.not(card_payment_id: nil).to_a.select { _1.card_payment.lesson_id && _1.card_payment.lesson.ends_at > now - 47.hours }) or return
    l = d.card_payment.lesson
    return if @gone[l.payer_id]
    call(:post, payer_of(l), "student/lessons/#{l.id}/disagreement", { what: "It didn't happen as written." }, note: "BESIDE DISPUTE")
  end

  def do_refund_by_hand
    r = someone(CardRefund.failed.where(updated_at: ..(now - 40.minutes)).order(:created_at, :id)) or return
    staff("refund settled by hand") { Payments::SendRefund.by_hand!(r, note: "Paid by PayNow", hicoach_paid_cents: r.amount_cents, by: @staff, now: now); true }
  end

  def do_extend
    b = someone(CreditBatch.where(expires_on: (now - 20.days)..(now + 60.days)).order(:created_at, :id)) or return
    staff("credit made longer") { Admin::ExtendCredit.call(b, to: [ b.expires_on, now.to_date ].max + (7 + @r.rand(40)).days, reason: "Asked", by: @staff, now: now); true }
  end

  def do_cover = (u = someone(UnpaidCharge.owing.where(covered_at: nil).order(:created_at, :id))) && staff("HiCoach pays the coach") { Payments::Unpaid.cover(u, by: @staff, now: now); @facts[:covered][u.id] = true }
  def do_mark_paid = (u = someone(UnpaidCharge.owing.order(:created_at, :id))) && (to = pick(%w[hicoach coach])) && staff("paid to #{to}") { Payments::Unpaid.mark_paid(u, to: to, by: @staff, now: now); true }
  def do_pay_back_again = (r = someone(CardRefund.failed.where.not(package_purchase_id: nil).order(:created_at, :id))) && staff("a leaving coach's refund again") { Payments::SendRefund.again!(r, by: @staff); true }

  # --- people who go ---
  def going(u, how)
    n = Lesson.where(status: "confirmed").where("starts_at > ?", now).then { u.roles.include?("coach") ? _1.where(coach_profile: CoachProfile.find_by(user: u)) : _1.where(payer: u) }.count
    @tally2["gone: #{how}#{' with lessons booked' if n.positive?}"] += 1
  end

  def do_coach_closes
    return if live_coaches.size < 3
    c = pick(live_coaches) or return
    a = call(:post, coach_user(c), "coach/account_closure", { confirm: Identity::CloseAccount::WORD })
    see("coach close refused", strings(a.body).join(" / "), c.slug, nil) unless a.ok?
    app(coach_user(c), "coach/account_closure").each { see("coach close page", _1, c.slug, nil) } unless a.ok?
    (@gone[c.user_id] = :closed; going(coach_user(c), "coach closed")) if a.ok?
  end

  def do_coach_removed
    return if live_coaches.size < 3
    c = pick(live_coaches) or return
    going(coach_user(c), "coach removed")
    staff_read("coaches/#{c.id}").each { see("staff before removal", _1, c.slug, nil) }
    staff("remove a coach") { Admin::CoachRemovals.remove(c, reason: "Asked", by: @staff, now: now); @gone[c.user_id] = :removed }
  end

  def do_student_closes
    s = pick(live_students)
    app(s, "student/account_closure").each { see("student close page", _1, s.name, nil) }
    going(s, "student or parent asked to close")
    a = call(:post, s, "student/account_closure", { confirm: Identity::CloseAccount::WORD })
    a.ok? ? (@gone[s.id] = :closed; @tally2["gone: student or parent closed"] += 1) : see("student close refused", strings(a.body).join(" / "), s.name, nil)
  end

  def do_switch_on
    before = @gone.dup
    super
    (before.keys - @gone.keys).each { phone(@by_id[_1]); @tokens&.delete(_1); @webs.delete(_1) }
  end

  def do_switch_off
    before = @gone.dup
    super
    (@gone.keys - before.keys).each { going(@by_id[_1], "switched off by staff, #{@by_id[_1].roles.first}") }
  end
end
