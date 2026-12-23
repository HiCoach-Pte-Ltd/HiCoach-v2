# What a screen says about money and credit before someone acts, compared with what then happens to them.
# The lesson is Sarah Koh's with Daniel, Thu 17 Dec 2026, 10:00 am, S$80, with a 24-hour window.
module WordsMatchMoney
  START = "2026-12-17 10:00".freeze
  EXPIRED = Date.new(2026, 12, 14)

  # How the lesson is paid. credit: [minutes, last day]; promo: percent off.
  PAID = {
    "card" => {},
    "credit" => { credit: [ [ 60 ] ] },
    "part credit" => { credit: [ [ 30 ] ] },
    "promo code" => { promo: 50 },
    "a code for the whole price" => { promo: 100 },
    "distance charge with no trip" => { surcharge_cents: 1000, surcharge_when_no_trip: true, credit: [ [ 60 ] ] },
    "distance charge only with a trip" => { surcharge_cents: 1000, surcharge_when_no_trip: false },
    "the lowest card payment" => { rate_cents: 300, credit: [ [ 55 ] ] },
    "free" => { rate_cents: 0 },
    "paid in the old app" => { paid_in_old_app: true },
    "expired credit" => { credit: [ [ 60, EXPIRED ] ] },
    "part expired credit" => { credit: [ [ 30, EXPIRED ], [ 30 ] ] }
  }.freeze

  def coach = coach_profiles(:daniel)
  def sarah = @sarah ||= User.find(users(:sarah_koh).id)
  def lesson = Lesson.find(@lesson.id)

  # Nil when the words match; else the line to read.
  def compare(paid, now, act)
    result = nil
    ActiveRecord::Base.transaction(requires_new: true) do
      with_payments do
        book(**PAID[paid])
        said = travel_to(now) { instance_exec(now, &act) }
        settle(@lesson.ends_at)
        did = outcome([ @lesson ], now)
        result = "#{paid}, #{Copy.day_time(now)}: said #{promised(said)}, did #{did}: #{said}" unless promised(said) == did
      end
      raise ActiveRecord::Rollback
    end
    @sarah = nil
    result
  end

  def book(credit: [], promo: nil, **attributes)
    give_card(sarah)
    credit.each { |minutes, last_day| give_credit(sarah, minutes, **{ expires_on: last_day }.compact) }
    code = PromoCode.create!(code: "SAVE#{promo}", coach_profile: coach, percent_off: promo) if promo
    travel_to(t("2026-12-12 08:45")) do
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t(START), ends_at: t(START) + 1.hour, promo_code: code, **attributes)
      CardHoldsJob.perform_now
    end
  end

  # The jobs that take the money and let go of holds, until after the lesson would have ended.
  def settle(ends_at)
    travel_to(ends_at + 6.minutes) do
      CardChargesJob.perform_now
      CardHoldsJob.perform_now
    end
  end

  # What happened: the cents taken from the card, and the minutes of credit that can be booked with again.
  def outcome(lessons, now)
    payments = CardPayment.where(lesson_id: lessons.map(&:id))
    assert_empty payments.select(&:held?), "a hold is still on the card"
    given = CreditBatch.where(lesson_id: lessons.map(&:id)).sum(:minutes)
    { cents: payments.sum { _1.charged_cents.to_i }, minutes: lessons.sum { Credits.back_minutes(_1, on: now.in_time_zone.to_date) } + given }
  end

  # What the words promise, in the same two figures.
  def promised(said)
    { cents: said.scan(/(?:you pay|is charged) S\$([\d,.]+\d)/).sum { |(sum)| (sum.delete(",").to_r * 100).to_i },
      minutes: said.scan(/((?:\d+ h )?(?:\d+ min )?)of credit (?:goes back|comes back|back for|for this weather)|lesson back as ((?:\d+ h )?(?:\d+ min )?)of credit|[Tt]he other ((?:\d+ h )?(?:\d+ min )?)goes back too/)
                   .sum { |found| minutes(found.compact.first) } }
  end

  def minutes(text) = text[/(\d+) h/, 1].to_i * 60 + text[/(\d+) min/, 1].to_i

  # "1.5 credits refunded" or "55 min of credit refunded" (Credits::Said).
  def refunded_minutes(line)
    (line[/([\d.]+) credits? refunded/, 1].to_f * 60).round + minutes(line[/([\dhmin ]+)of credit refunded/].to_s)
  end
end
