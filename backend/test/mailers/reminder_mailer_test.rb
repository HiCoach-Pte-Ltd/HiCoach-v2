require "test_helper"

# The reminders that are also emailed (Emails::Urgent), and who gets them.
class ReminderMailerTest < ActionMailer::TestCase
  include ActiveJob::TestHelper

  # Before the times these emails ask for an answer by: later, they aren't sent.
  setup { travel_to t("2026-12-10 09:00") }

  def marcus = users(:marcus)
  def lesson = lessons(:marcus_today)

  def record(kind, user: marcus, lesson: self.lesson, **data)
    Notify.record(user: user, kind: kind, lesson: lesson, data: data)
  end

  # The one email that recording the notification sends.
  def email_for(kind, **data)
    assert_emails(1) { perform_enqueued_jobs { record(kind, **data) } }
    ActionMailer::Base.deliveries.last
  end

  def words(mail) = mail.text_part.body.to_s.squish

  test "the bank wants to approve a payment: what to do, by when, and the page to do it on" do
    mail = email_for("lesson_needs_approval", approve_by: "2026-12-11T09:00:00+08:00", amount_cents: 8000)
    assert_equal [ [ "marcus.tan@example.sg" ], "Approve the payment for your lesson on Sat 12 Dec" ], [ mail.to, mail.subject ]
    assert_equal "HiCoach <no-reply@hicoach.app>", mail[:from].value
    assert_equal [ [ "hello@hicoach.app" ], "hello@hicoach.app" ], [ mail.reply_to, mail.smtp_envelope_from ]
    text = words(mail)
    assert_includes text, "Hi Marcus,"
    assert_includes text, "Your bank wants you to approve S$80 for your lesson with Daniel on Sat 12 Dec, 9:00 am."
    assert_includes text, "Approve it by Fri 11 Dec, 9:00 am, or the lesson is cancelled."
    assert_includes text, "Approve the payment: https://hicoach.app/account/pay/#{lesson.id}"
    assert_includes mail.html_part.body.to_s, "https://hicoach.app/account/pay/#{lesson.id}"
  end

  test "every reminder ends with the link that stops them, and tells mail apps where their own button goes" do
    mail = email_for("lesson_unpaid", amount_cents: 8000)
    stop = Emails.stop_url(marcus)
    assert_includes words(mail), "I no longer want to receive reminders: #{stop}"
    assert_includes mail.html_part.body.to_s, "I no longer want to receive reminders"
    assert_includes words(mail), "These emails come when a lesson, class or package needs you, or a coach's price changes."
    assert_equal [ "<#{stop}>", "List-Unsubscribe=One-Click" ], [ mail["List-Unsubscribe"].value, mail["List-Unsubscribe-Post"].value ]
    assert_equal marcus, Emails.user_for(stop.split("/").last)
  end

  test "every email says where to write for help" do
    help = "Need help? Write to hello@hicoach.app."
    [ email_for("lesson_unpaid", amount_cents: 8000), CodeMailer.password_changed(marcus) ].each do |mail|
      assert_includes words(mail), help
      assert_includes mail.html_part.body.to_s, help
      # The words are as big on a phone as on a computer.
      assert_select Nokogiri::HTML5(mail.html_part.body.to_s), "meta[name=viewport][content*='width=device-width']"
    end
  end

  # Ink on a mail app's own dark background can't be read, so every email brings its own.
  test "every email sets its background with its text's colours, for a mail app in dark mode" do
    [ email_for("lesson_unpaid", amount_cents: 8000), CodeMailer.code("a@example.sg", "Marcus", "482913", EmailCodes::PURPOSES["password_reset"], t("2026-12-12 09:00")) ].each do |mail|
      page = Nokogiri::HTML5(mail.html_part.body.to_s)
      assert_select page, "meta[name=color-scheme][content=light]"
      assert_select page, "body > div[style*='overflow-wrap: anywhere']"
      page.css("p").each { |line| assert line.ancestors("div[style*='background: #FFFFFF']").any?, line.text }
    end
  end

  test "a lesson that isn't paid for: how much, and that booking waits for it" do
    mail = email_for("lesson_unpaid", amount_cents: 8000)
    assert_equal "Your lesson on Sat 12 Dec isn't paid for yet", mail.subject
    text = words(mail)
    assert_includes text, "S$80 for your lesson with Daniel on Sat 12 Dec, 9:00 am isn't paid for yet."
    assert_includes text, "You can't book another lesson until it's paid."
    assert_includes text, "Pay now: https://hicoach.app/account/card"
  end

  test "a payment that couldn't be held: the lesson is cancelled, and a parent reads the child's name" do
    mail = email_for("lesson_hold_failed", series_ended: false)
    assert_equal "Your lesson on Sat 12 Dec is cancelled", mail.subject
    assert_includes words(mail), "We couldn't hold the payment, so your lesson with Daniel on Sat 12 Dec, 9:00 am " \
                                 "is cancelled. Nothing was charged. Check your card, then book again."
    assert_not_includes words(mail), "weekly lessons"

    lisa = nil
    perform_enqueued_jobs { lisa = record("lesson_hold_failed", user: users(:lisa), lesson: lessons(:chloe_today), series_ended: true) }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ [ users(:lisa).email ], "Chloe's lesson on Sat 12 Dec is cancelled" ], [ mail.to, mail.subject ]
    assert_includes words(mail), "It was the third time, so the weekly lessons have stopped too."
    assert lisa.reload.emailed_at
  end

  test "a card that failed: the email says so, and to book again with a new card" do
    mail = email_for("lesson_hold_failed", series_ended: false, card_failed: true)
    assert_includes words(mail), "Your card failed, so your lesson with Daniel on Sat 12 Dec, 9:00 am is cancelled. " \
                                 "Nothing was charged. You can book it again with a new card."
    assert_includes words(mail), "Add a new card: https://hicoach.app/account/card"
  end

  test "Airwallex couldn't be reached: the email doesn't blame the card or send anyone to it" do
    mail = email_for("lesson_hold_failed", series_ended: false, out_of_reach: true)
    assert_includes words(mail), "HiCoach couldn't reach the bank to hold the payment for your lesson with Daniel on Sat 12 Dec, 9:00 am, so it's cancelled. " \
                                 "Nothing was charged, and nothing is wrong with your card. You can book it again."
    assert_includes words(mail), "Book again: https://hicoach.app/#{lesson.coach_profile.slug}"
    assert_no_match "account/card", mail.html_part.body.to_s

    mail, place = class_email("class_place_lost", weekly_ended: false, out_of_reach: true)
    assert_includes words(mail), "so it's given up. Nothing was charged, and nothing is wrong with your card. You can join again if there is still space."
    assert_includes words(mail), "See the class: https://hicoach.app/g/#{place.group_class.shared_code}"
  end

  test "a payment not approved in time: the email says so, and to book again" do
    mail = email_for("lesson_hold_failed", series_ended: false, not_approved: true)
    assert_includes words(mail), "Book again: https://hicoach.app/#{lesson.coach_profile.slug}"
    assert_no_match "account/card", mail.html_part.body.to_s

    mail, place = class_email("class_place_lost", weekly_ended: false, not_approved: true)
    assert_includes words(mail), "See the class: https://hicoach.app/g/#{place.group_class.shared_code}"
  end

  test "the student who started the class lost their place, so there is no class to join again" do
    { { out_of_reach: true } => "nothing is wrong with your card.", { not_approved: true } => "in time, so it's given up. Nothing was charged." }.each do |why, said|
      mail, = class_email("class_place_lost", weekly_ended: false, for_everyone: true, **why)
      assert_includes words(mail), "#{said} Chloe started it, so the class is cancelled for everyone."
      assert_no_match(/join again|Check your card/, words(mail))
    end
    mail, = class_email("class_place_lost", weekly_ended: true, for_everyone: true, not_approved: true)
    assert_includes words(mail), "It was the third time a payment couldn't be held, and Chloe started it, so the entire series is cancelled for everyone."
  end

  test "a hold lost close to the lesson: fix it, or the coach can call the lesson off" do
    mail = email_for("lesson_hold_lost", amount_cents: 8000)
    assert_equal "Fix the payment for your lesson on Sat 12 Dec", mail.subject
    assert_includes words(mail), "We can't hold S$80 on your card any more for your lesson with Daniel on Sat 12 Dec, 9:00 am."
    assert_includes words(mail), "Until it's held, Daniel can call the lesson off."
    assert_includes words(mail), "Fix the payment: https://hicoach.app/account/pay/"
  end

  test "only the person paying is emailed a reminder: not the coach, and nothing for other notices" do
    assert_no_enqueued_emails do
      coach = record("lesson_hold_lost", user: users(:daniel), amount_cents: 8000)
      assert_nil coach.emailed_at
      record("reschedule_withdrawn", starts_at: "2026-12-13T09:00:00+08:00")
      record("lesson_credit_given", minutes: 30)
    end
  end

  test "the test server never emails its sample people, whose addresses are made up" do
    ENV["HICOACH_STAGING"] = "1"
    assert_no_enqueued_emails { record("lesson_unpaid", amount_cents: 8000) }
    marcus.update!(email: "marcus@hicoach.app")
    assert_enqueued_emails(1) { record("lesson_unpaid", amount_cents: 8000) }
  ensure
    ENV.delete("HICOACH_STAGING")
  end

  test "an email is tried again when the mail server can't be reached" do
    assert_equal SendEmailJob, ReminderMailer.delivery_job
    job = SendEmailJob.new("ReminderMailer", "urgent", "deliver_now", args: [])
    job.define_singleton_method(:perform) { |*, **| raise Net::OpenTimeout }
    assert_enqueued_with(job: SendEmailJob) { job.perform_now }

    # Down for hours: tried again for about 11 hours, at least every hour, whatever way it can't be reached, and then it is an error.
    [ Errno::ECONNREFUSED, SocketError, EOFError ].each do |down|
      clear_enqueued_jobs
      job = SendEmailJob.new("ReminderMailer", "urgent", "deliver_now", args: [])
      job.define_singleton_method(:perform) { |*, **| raise down }
      17.times { job.perform_now }
      waits = enqueued_jobs.map { Time.zone.parse(_1["scheduled_at"]) - Time.current }
      assert_in_delta 11.5.hours, waits.sum, 1.5.hours
      assert_operator waits.max, :<, 70.minutes
      assert_raises(down) { job.perform_now }
    end
  end

  test "someone who stopped reminder emails gets none, and the notice is still recorded" do
    marcus.update!(reminder_emails_stopped_at: Time.current)
    assert_no_enqueued_emails do
      notice = record("lesson_unpaid", amount_cents: 8000)
      assert notice.persisted?
      assert_nil notice.emailed_at
    end
  end

  # Chloe's place in a class of Daniel's on Wed 16 Dec, paid by Lisa.
  def class_place
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), capacity: 4, min_students: 2,
                                     starts_at: Time.zone.parse("2026-12-16T08:00:00+08:00"), ends_at: Time.zone.parse("2026-12-16T09:00:00+08:00"),
                                     location_name: "Kallang Tennis Centre", title: "Beginners' clinic", cancellation_window_hours: 24,
                                     rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
  end

  def class_email(kind, **data)
    place = class_place
    assert_emails(1) do
      perform_enqueued_jobs do
        [ users(:lisa), users(:daniel) ].each { Notify.record(user: _1, kind: kind, data: GroupClasses.place_data(place).merge(data)) }
      end
    end
    [ ActionMailer::Base.deliveries.last, place ]
  end

  test "a place in a class: approving its payment, losing it, and one that isn't paid for, to the payer only" do
    mail, place = class_email("class_needs_approval", approve_by: "2026-12-15T08:00:00+08:00", amount_cents: 6000)
    assert_equal [ users(:lisa).email ], mail.to
    assert_includes words(mail), "Your bank wants you to approve S$60 for Chloe's place in Beginners' clinic with Daniel on Wed 16 Dec, 8:00 am. " \
                                 "Approve it by Tue 15 Dec, 8:00 am, or the place is given up."
    assert_includes words(mail), "https://hicoach.app/account/pay/class/#{place.id}"

    place.group_class.destroy!
    mail, = class_email("class_place_lost", weekly_ended: false)
    assert_equal "Chloe's place in the class on Wed 16 Dec is given up", mail.subject
    assert_includes words(mail), "Nothing was charged."
    assert_not_includes words(mail), "third time"
    assert_not_includes words(mail), "other weeks"

    GroupClass.where(title: "Beginners' clinic").destroy_all
    mail, = class_email("class_place_lost", weekly_ended: false, checking: true)
    assert_includes words(mail), "so the place is given up. HiCoach is still checking the payment. You can join again"
    assert_not_includes words(mail), "Nothing was charged"

    GroupClass.where(title: "Beginners' clinic").destroy_all
    mail, = class_email("class_place_lost", weekly_ended: false, taken_cents: 6000)
    assert_includes words(mail), "so the place is given up. But S$60 was taken from your card for it. HiCoach is sorting it out. See the class: https://hicoach.app/g/"
    assert_not_includes words(mail), "Nothing was charged"
    assert_not_includes words(mail), "join again"

    GroupClass.where(title: "Beginners' clinic").destroy_all
    mail, = class_email("class_place_lost", weekly_ended: false, taken_cents: 6000, out_of_reach: true)
    assert_includes words(mail), "so it's given up. But S$60 was taken from your card for it. HiCoach is sorting it out."
    assert_not_includes words(mail), "Nothing was charged"

    GroupClass.where(title: "Beginners' clinic").destroy_all
    mail, = class_email("class_place_lost", weekly_ended: false, taken_settled: true)
    assert_includes words(mail), "so the place is given up."
    assert_not_includes words(mail), "Nothing was charged"

    GroupClass.where(title: "Beginners' clinic").destroy_all
    mail, = class_email("class_unpaid", amount_cents: 5000)
    assert_includes words(mail), "S$50 for Chloe's place in Beginners' clinic with Daniel on Wed 16 Dec, 8:00 am isn't paid for yet."
  end

  test "a month of a weekly class that isn't paid, and the place that went with it, to the payer only" do
    first = class_place.group_class
    series = GroupClassSeries.create!(coach_profile: first.coach_profile, sport: first.sport, weekday: 3, start_minute: 480, duration_minutes: 60,
                                      starts_on: Date.new(2026, 12, 16), location_name: first.location_name, capacity: 4, min_students: 1,
                                      rates: first.rates, title: first.title, cancellation_window_hours: 24, weather_step_minutes: 30,
                                      monthly_price_cents: 18_000)
    first.update!(group_class_series: series)
    month = ClassMonth.create!(group_class_series: series, learner: learners(:chloe), payer: users(:lisa), month: Date.new(2027, 1, 1),
                               joining: false, value_cents: 18_000, amount_cents: 18_000, status: "unpaid")
    data = { group_class_id: first.id, class_month_id: month.id, amount_cents: 18_000, pay_by: "2027-01-05T08:00:00+08:00" }
    written = [ [ "class_month_unpaid", data.merge(reason: "issuer_declined") ], [ "class_month_lost", data ] ].map do |kind, about|
      assert_emails(1) do
        perform_enqueued_jobs { [ users(:lisa), users(:daniel) ].each { Notify.record(user: _1, kind: kind, data: about) } }
      end
      words(ActionMailer::Base.deliveries.last)
    end
    assert_includes written.first, "Your card was declined, so S$180 for January isn't paid. It's for Chloe's place in Beginners' clinic with Daniel, every Wednesday."
    assert_includes written.first, "Pay it by Tue 5 Jan, 8:00 am, or the place is given up."
    assert_includes written.first, "https://hicoach.app/account/pay/month/#{month.id}"
    assert_includes written.last, "January wasn't paid for in time, so Chloe's place in Beginners' clinic with Daniel is given up."
  end

  # Whether the email about this notice still goes, when its turn comes after what the block changes.
  def sent_after?(notice)
    was = ActionMailer::Base.deliveries.size
    yield
    ReminderMailer.urgent(Notification.find(notice.id)).deliver_now
    ActionMailer::Base.deliveries.size > was
  end

  def paid_for(status, **about) = CardPayment.create!(payer: users(:marcus), payment_card: give_card(users(:marcus)), status: status, amount_cents: 8000, **about)
  def owed(**about) = UnpaidCharge.create!(payer: users(:marcus), amount_cents: 8000, reason: "declined", **about)

  test "an email whose turn comes late isn't sent once the lesson has its money, is paid for or is cancelled" do
    approve = record("lesson_needs_approval", approve_by: "2026-12-11T09:00:00+08:00", amount_cents: 8000)
    lost = record("lesson_hold_lost", amount_cents: 8000)
    card = record("lesson_card_missing", add_by: "2026-12-11T09:00:00+08:00")
    asks = [ approve, lost, card ]
    failed = record("lesson_hold_failed", card_failed: true)
    asks.each { assert sent_after?(_1) { }, _1.kind }

    held = paid_for("held", lesson: lesson)
    asks.each { assert_not sent_after?(_1) { }, "#{_1.kind}: the money is held" }
    held.destroy!
    lesson.update_columns(status: "cancelled")
    asks.each { assert_not sent_after?(_1) { }, "#{_1.kind}: cancelled" }
    assert sent_after?(failed) { }, "it says what happened"

    unpaid = record("lesson_unpaid", amount_cents: 8000)
    charge = owed(lesson: lesson)
    assert sent_after?(unpaid) { }
    assert_not sent_after?(unpaid) { charge.update!(paid_at: Time.current) }
  end

  test "an email whose turn comes late isn't sent once credit pays for the whole lesson" do
    asks = [ record("lesson_needs_approval", approve_by: "2026-12-11T09:00:00+08:00", amount_cents: 8000), record("lesson_hold_lost", amount_cents: 8000),
             record("lesson_card_missing", add_by: "2026-12-11T09:00:00+08:00") ]
    credit = ->(minutes) do
      Credits::TopUp.call(CreditBatch.create!(payer: marcus, coach_profile: lesson.coach_profile, sport: lesson.sport, source: "waiver", minutes: minutes,
                                              added_at: Time.current, expires_on: Date.new(2027, 12, 1)))
    end
    credit.(30)
    asks.each { assert sent_after?(_1) { }, "#{_1.kind}: the card still pays part" }
    credit.(lesson.duration_minutes)
    asks.each { assert_not sent_after?(_1) { }, "#{_1.kind}: credit pays for it all" }
  end

  test "several lessons that need a card: the email goes while one of them still does" do
    other = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
    ask = { add_by: "2026-12-11T09:00:00+08:00" }
    notice = record("lesson_card_missing", **ask, lessons: [ { id: lesson.id, **ask }, { id: other.id, **ask } ])
    assert sent_after?(notice) { lesson.update_columns(status: "cancelled") }
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Add your card for 1 lesson", mail.subject
    assert_includes mail.text_part.body.to_s.squish, "This lesson needs one: Your lesson with Daniel on Mon 14 Dec, 9:00 am is cancelled if there is no card by"
    assert_not_includes mail.text_part.body.to_s, Copy.day_time(lesson.starts_at)
    assert_not sent_after?(notice) { paid_for("held", lesson: other) }
  end

  test "a card asked for by a time that has passed when the email is sent: it says now" do
    ask = { add_by: "2026-12-10T10:00:00+08:00" }
    lesson.update_columns(starts_at: t("2026-12-11 10:00"), ends_at: t("2026-12-11 11:00"))
    one = record("lesson_card_missing", **ask)
    several = record("lesson_card_missing", **ask, lessons: [ { id: lesson.id, **ask } ])
    said = -> { [ one, several ].map { |notice| sent_after?(notice) { } && words(ActionMailer::Base.deliveries.last) } }
    before = said.call
    assert_includes before.first, "Add your card by Thu 10 Dec, 10:00 am, or the lesson is cancelled."
    assert_includes before.last, "is cancelled if there is no card by Thu 10 Dec, 10:00 am."

    travel_to t("2026-12-10 10:01")
    late = said.call
    assert_includes late.first, "Add your card now, or the lesson is cancelled."
    assert_includes late.last, "Your lesson with Daniel on Fri 11 Dec, 10:00 am is cancelled unless you add a card now."
  end

  test "the same for a class: a place approved, paid for or given up, a free place that is taken, and a month that is paid" do
    place = class_place
    group_class = place.group_class
    place_notice = ->(kind, **data) { Notify.record(user: users(:lisa), kind: kind, data: GroupClasses.place_data(place).merge(data)) }
    approve = place_notice.("class_needs_approval", approve_by: "2026-12-15T08:00:00+08:00", amount_cents: 6000)
    given = place_notice.("class_place_given", free_until: "2026-12-10T10:00:00+08:00")
    unpaid = place_notice.("class_unpaid", amount_cents: 5000)
    wait = GroupClassWait.create!(group_class: group_class, learner: learners(:marcus), payer: marcus, status: "waiting")
    open_place = Notify.record(user: marcus, kind: "class_place_open", data: { group_class_id: group_class.id, wait_id: wait.id, title: "Beginners' clinic" })
    [ approve, given, unpaid, open_place ].each { assert sent_after?(_1) { }, _1.kind }

    held = paid_for("held", group_class_place: place)
    assert_not sent_after?(approve) { }
    held.destroy!
    assert_not sent_after?(unpaid) { owed(group_class_place: place).update!(paid_at: Time.current) }
    assert_not sent_after?(open_place) { group_class.update_columns(capacity: 1) }
    group_class.update_columns(capacity: 4)
    assert_not sent_after?(open_place) { wait.update!(status: "left") }
    place.update_columns(status: "cancelled")
    [ approve, given ].each { assert_not sent_after?(_1) { }, _1.kind }
  end

  test "a package bought again since, and an account closed since: no email" do
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 76_000, expiry_weeks: 52, payout: "per_lesson")
    buy = -> do
      PackagePurchase.create!(package: package, coach_profile: package.coach_profile, sport: package.sport, payer: marcus, hours: 10, price_cents: 76_000,
                              expiry_weeks: 52, payout: "per_lesson", status: "paid", charged_cents: 76_000, paid_at: Time.current)
    end
    bought = travel_to(t("2026-12-01 10:00")) { buy.call }
    travel_to t("2026-12-10 09:00")
    data = { purchase_id: bought.id, hours: 10, sport_name: "Tennis", coach_name: "Daniel Reyes", price_cents: 76_000, link_url: "https://hicoach.app/p/K7QM4-XP2RD" }
    notice = Notify.record(user: marcus, kind: "package_renewal_declined", data: data)
    assert sent_after?(notice) { }
    assert_not sent_after?(notice) { buy.call }

    unpaid = record("lesson_unpaid", amount_cents: 8000)
    assert_not sent_after?(unpaid) { marcus.update_columns(closed_at: Time.current) }
    assert_no_enqueued_emails { record("lesson_unpaid", user: User.find(marcus.id), amount_cents: 8000) }
  end
end
