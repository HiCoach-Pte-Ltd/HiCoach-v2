# YEAR2=1: HiCoach in its second year. 60 students a coach, over the new year. Prices change daily, the fee changes in the middle of
# December the way staff do it, two parents take over each other's bookings, a coach is removed and taken back, and at the end each
# coach's yearly statement is worked out again from Airwallex's list (docs/requirements.md: "the month of the lesson").
module Year2
  def build_world(**)
    super
    WeeklyAvailability.update_all(end_minute: 24 * 60)
  end

  # Every sixth login is the other parent of the child three before it.
  def make_student(i)
    return super unless i % 3 == 0
    User.create!(email: "student#{i}@example.sg", name: "#{World::FIRST[i % 26]}#{i} Tan", roles: %w[parent], password: "sim-password-1", password_confirmation: "sim-password-1")
        .tap { |u| GuardianLink.create!(parent: u, learner: i % 6 == 3 ? Learner.find_by!(name: "Kid#{i - 3} Tan") : Learner.create!(name: "Kid#{i} Tan", birth_year: 2015)) }
  end

  # One parent cancels, and the other books the same: from then on the other pays.
  def do_swap_payer
    kids = GuardianLink.group(:learner_id).having("count(*) > 1").pluck(:learner_id)
    weekly = chance(0.6)
    l = someone(booked.where(learner_id: kids).where(weekly ? "recurring_series_id IS NOT NULL" : "recurring_series_id IS NULL")) or return
    a = payer_of(l)
    b = @by_id[GuardianLink.where(learner_id: l.learner_id).where.not(parent_id: a.id).pick(:parent_id)]
    return if [ a.id, b.id, coach_of(l).user_id ].any? { @gone[_1] }
    student_cancels(l, scope: weekly ? "all_later" : "this_lesson")
    return unless l.reload.status == "cancelled"
    add_card(b) unless card?(b)
    r = call(:post, b, "student/coaches/#{coach_of(l).slug}/booking", { times: [ iso(l.starts_at) ], length: l.duration_minutes, repeat: weekly, sport_id: l.sport_id, learner_id: l.learner_id, court_booker: "coach" }, note: "SWAP")
    @counts[[ "swap who pays", r.ok? ? "ok" : r.code.to_s ]] += 1
  end

  def year2_day(d)
    # The last hour of the year with every coach: taught in December, charged in January.
    night = Time.zone.local(@start.year, 12, 31, 23)
    if (now + 1.day..now + 6.days).cover?(night)
      live_coaches.each do |c|
        next if Lesson.where(coach_profile: c, status: "confirmed").where("starts_at < ? AND ends_at > ?", night + 1.hour, night).exists?
        s = live_students.find { |x| favourite_coach(x) == c && !CreditBatch.exists?(payer_id: x.id, coach_profile_id: c.id) && (card?(x) || (add_card(x); card?(x))) } or next
        call(:post, s, "student/coaches/#{c.slug}/booking", { times: [ iso(night) ], length: 60, repeat: false, sport_id: @tennis.id, learner_id: (learner(s).id if s.roles.include?("parent")), court_booker: "coach" }.compact, note: "LAST HOUR")
        l = Lesson.find_by(coach_profile: c, starts_at: night, status: "waiting_for_coach") and call(:post, coach_user(c), "coach/bookings/#{l.id}/accept", {}, note: "LAST HOUR") rescue note("last hour: #{$!.message[0, 200]}")
      end
    end
    if d == 2
      on = (now + 15.days).to_date
      staff("change the fee from #{on}") { Fees::Change.enter!(staff: @staff, percent: "4", flat: "1.20", package_flat: "0.60", package_hour: "0.45", starts_on: on.iso8601, now: now) }
      wrong!("the fee change wasn't taken") unless Fees.coming(now)
    end
    remove_a_coach.then { @back_on = d + 4 } if d == 12 || d == 27
    if d == @back_on
      c = @coaches.find { @gone[_1.user_id] == :removed } or return
      staff("take a removed coach back") { Admin::AccountSwitches.on(User.find(c.user_id), by: @staff, now: now); @gone.delete(c.user_id) }
      wrong!("#{c.slug} isn't back") if @gone[c.user_id] || c.reload.removed_at
    end
  end

  # --- the yearly statement, from Airwallex's list ---------------------------------------------------------
  def audit_statements
    taken = @bank.book.values.select { _1.taken.positive? }.index_by(&:id)
    if ENV["PLANT"] # does this check catch anything? a payment written S$5 too high, and a lesson of December that says January
      one, two = CardPayment.where(status: "charged").where.not(lesson_id: nil).order(:created_at).first(2)
      one.update_columns(charged_cents: one.charged_cents + 500)
      l = Lesson.where(status: "completed", id: CoachEarning.where(source: "lesson_charge").select(:lesson_id)).where(starts_at: ...Time.zone.local(@start.year + 1)).order(:starts_at).last
      CoachEarning.where(lesson: l).update_all(earned_at: Time.zone.local(@start.year + 1, 1, 9)) if l
      note("planted: #{one.lesson_id} and #{l&.id}")
    end
    @coaches.each do |c|
      sum = Hash.new { |h, y| h[y] = Hash.new(0) }
      loose = Hash.new(0)
      add = ->(at, what, cents) { sum[at.in_time_zone.year][what] += cents }
      earned = CoachEarning.where(coach_profile: c, source: %w[lesson_charge cancellation_charge]).pluck(:lesson_id, :earned_at).to_h
      # The year money counts in: that of the lesson, or of the cancelling, when it was paid within a day of it (M173).
      counts = lambda do |paid, starts, ends, went, cancelled|
        next starts if went && paid < ends + 1.day
        !went && cancelled && paid < cancelled + 1.day ? cancelled : paid
      end
      # And of credit that ended unused: its last day, when it was paid the day after.
      ended = ->(e, b) { b.expires_on && e.earned_at.in_time_zone.to_date == b.expires_on + 1 ? b.expires_on.in_time_zone : e.earned_at }
      card = lambda do |o, starts, ends, went, cancelled|
        o.card_payments.select { _1.status == "charged" }.each do |p|
          b = taken[p.intent_id] or next wrong!("STATEMENT #{p.intent_id} was charged and isn't in Airwallex's list")
          # Money taken before the lesson is the coach's only once the lesson is over, or is cancelled late.
          paid = p.taken_early_at && earned[o.id] || b.taken_at
          # What nobody earned, such as a distance charge for no trip or what a class didn't cost, was never paid to the coach, so it doesn't count.
          unearned, back = p.card_refunds.reject { _1.id == p.left_over_payment&.card_refund_id }.partition(&:over_class_cost?)
          add[counts[paid, starts, ends, went, cancelled], "lessons and classes by card", b.taken - p.left_over_payment&.amount_cents.to_i - unearned.sum(&:amount_cents)]
          # A refund that Airwallex refused is off the coach too: it waits for staff.
          back.each { |r| add[r.created_at, "given back", -r.amount_cents] }
        end
        # Given back by hand at Airwallex, when staff said that the coach pays (M177), and credit given back as money (M175).
        add[@facts[:by_hand][o.id][:at], "given back", -by_hand_cents(o.id)] if coach_pays_by_hand?(o)
        CardRefund.where.not(package_purchase_id: nil).where(disagreement_id: o.disagreement).where.not(status: "failed").each { |r| add[r.created_at, "given back", -r.amount_cents] } if o.disagreement
        u = o.unpaid_charge
        add[u.paid_at, "let go", -u.amount_cents] if u&.covered_at && u.paid_to == "nobody"
        add[u.covered_at || u.paid_at, "paid by HiCoach or outside", u.amount_cents] if u && (u.covered_at || (u.paid_at && u.paid_to == "hicoach")) && o.card_payments.none? { _1.status == "charged" }
      end
      with = [ :disagreement, { card_payments: %i[left_over_payment card_refunds] } ]
      Lesson.where(coach_profile: c).includes(:unpaid_charge, :cancellation, *with).find_each { |l| card[l, l.starts_at, l.ends_at, l.status == "completed", l.cancellation&.cancelled_at] }
      GroupClassPlace.joins(:group_class).where(group_classes: { coach_profile_id: c.id }).includes(:unpaid_charge, :group_class, *with)
                     .find_each { |p| g = p.group_class; card[p, g.starts_at, g.ends_at, g.status == "open", g.cancelled_at] }
      PackagePurchase.paid.where(coach_profile: c).includes(:card_disputes, credit_batch: { credit_uses: { lesson: :cancellation } }).find_each do |p|
        cents, b = p.charged_cents, p.credit_batch
        cents = taken[p.intent_id]&.taken.to_i if p.card_payment_id.nil?
        if p.card_disputes.any? || p.paid_back_cents.positive? || b.paid_back_minutes.positive?
          # What the bank or a removal took part of: its entries, as HiCoach wrote them.
          @odd = @odd.to_i + 1
          total = p.coach_cents
          p.coach_earnings.where("source LIKE 'package_%'").where.not(source: "package_paid_back").includes(:lesson).each do |e|
            l = e.lesson
            at = if e.source == "package_credit_expired" then ended[e, b]
            elsif l then counts[e.earned_at, l.starts_at, l.ends_at, l.status == "completed", l.cancellation&.cancelled_at]
            else e.earned_at
            end
            add[at, "packages", total.zero? ? 0 : Rational(e.amount_cents * cents, total)]; loose[at.in_time_zone.year] += 1
          end
          # While the bank has the whole payment, HiCoach keeps no fee on what the coach had of it, nor on a lesson taught with
          # its credit since. All of that comes back when it is won (M237).
          whole = @bank.transactions(from: Time.at(0)).select { |x| x.amount_cents.abs == taken[p.intent_id]&.taken && p.card_disputes.any? { _1.airwallex_id == x.source_id } }
          whole.select { _1.type == "DISPUTE" }.each do |x|
            won = whole.find { _1.type == "DISPUTE_REVERSAL" && _1.source_id == x.source_id && _1.at >= x.at }
            fees = p.coach_earnings.select { CoachEarning::PACKAGE_SOURCES.include?(_1.source) && (won.nil? || _1.earned_at < won.at) }
                    .map { |e| [ [ e.earned_at, x.at ].max, total.zero? ? 0 : Rational(e.amount_cents * cents, total) - e.amount_cents ] }
            [ *fees.map { |at, fee| [ at, -fee ] }, ([ won.at, fees.sum(&:last) ] if won) ].compact.each { |at, fee| add[at, "HiCoach's fee, with the bank", fee]; loose[at.in_time_zone.year] += 1 }
          end
        elsif p.payout == "upfront" then add[p.paid_at, "packages", p.coach_cents.zero? ? 0 : cents]
        elsif p.coach_cents.positive?
          used = b.credit_uses.select { _1.status == "used" }
          used.each do |u|
            l = u.lesson
            e = p.coach_earnings.find { _1.lesson_id == l.id && _1.source == "package_credit_used" } # not what went back of it
            next if e.nil? # paid as expired before (Packages::Earn.paid_as_expired): counted with those below
            at = counts[e.earned_at, l.starts_at, l.ends_at, l.status == "completed", l.cancellation&.cancelled_at]
            add[at, "packages", Rational(cents * e.amount_cents, p.coach_cents)]; loose[at.in_time_zone.year] += 1
          end
          p.coach_earnings.select { _1.source == "package_credit_expired" }.each { |e| at = ended[e, b]; add[at, "packages", Rational(cents * e.amount_cents, p.coach_cents)]; loose[at.in_time_zone.year] += 1 }
        end
      end
      CoachEarning.where(coach_profile: c, source: %w[chargeback chargeback_returned package_paid_back promo_code promo_code_returned]).includes(:lesson).each do |e|
        l = e.lesson
        at = e.source.start_with?("promo") && l&.status == "completed" && e.earned_at < l.ends_at + 1.day ? l.starts_at : e.earned_at
        add[at, e.source.start_with?("promo") ? "HiCoach's codes" : "disputed or paid back", e.amount_cents]
      end
      [ @start.year, @start.year + 1 ].each do |y|
        s = Coach::IncomeStatement.new(CoachProfile.find(c.id), year: y, now: now)
        next note("STATEMENT #{c.slug} has no #{y}") unless s.year == y
        mine = sum[y].values.sum
        puts "STATEMENT #{c.slug} #{y}: students paid #{s.paid}, fee #{s.fee}, received #{s.received}; from Airwallex's list #{mine.round} (#{sum[y].map { |k, v| "#{k} #{v.round}" }.join(', ')})"
        wrong!("STATEMENT #{c.slug} #{y}: students paid #{s.paid}, and Airwallex's list makes #{mine.to_f.round(2)}: #{sum[y].transform_values { _1.to_f.round(2) }}") if (s.paid - mine).abs > loose[y]
        got = CoachEarning.where(coach_profile: c).counted_in(Time.zone.local(y)...Time.zone.local(y + 1)).sum(:amount_cents)
        wrong!("STATEMENT #{c.slug} #{y}: received #{s.received}, the wallet's entries #{got}") if s.received != got
        next if @gone[c.user_id]
        a = call(:get, coach_user(c), "coach/income_statement", { year: y })
        wrong!("STATEMENT #{c.slug} #{y}: the app says #{a.body}") if a["received"] != Copy.signed_money(s.received) || a["paid"] != Copy.signed_money(s.paid)
        csv = s.to_csv.lines.last.strip.split(",").last(3).map { (_1.to_r * 100).to_i }
        wrong!("STATEMENT #{c.slug} #{y}: the spreadsheet says #{csv}") if csv.map(&:abs) != [ s.paid, s.fee, s.received ].map(&:abs)
      end
    end
    late = @bank.book.values.count { |b| b.taken_at && b.taken_at.in_time_zone.year == @start.year + 1 && (l = CardPayment.find_by(intent_id: b.id)&.lesson) && l.starts_at.in_time_zone.year == @start.year }
    fees = Lesson.group(:fee_id).count.values
    lines = @bank.transactions(from: Time.at(0)).select { _1.at.in_time_zone.year == @start.year }.group_by(&:type).transform_values { |v| v.sum(&:amount_cents) }
    puts "YEAR2 #{@start.year} at Airwallex: #{lines}; lessons of December charged in January #{late}; lessons by fee #{fees}; packages the bank or a removal took part of #{@odd.to_i}; swaps #{@counts[[ 'swap who pays', 'ok' ]]}"
  end
end
Sim.prepend(Year2)
