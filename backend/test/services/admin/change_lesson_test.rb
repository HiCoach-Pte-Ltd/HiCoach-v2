require "test_helper"

# Staff changing an upcoming lesson (spec, students piece of the admin panel, decided by Joshua on
# 9 Dec 2026). Sat 12 Dec 2026, 8:45 am. Daniel teaches Chloe on Saturdays at 11 am (Sat 19 Dec and
# Sat 2 Jan made; his holiday is Thu 24 - Sun 27 Dec); Priya has Sun 13 Dec at 8 am. Fridays are free.
class AdminChangeLessonTest < ActiveSupport::TestCase
  NOW = "2026-12-12 08:45"

  setup { @sam = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: []) }

  def lisa = users(:lisa)
  def series = recurring_series(:chloe_saturdays)

  def change(lesson, reason: "Both agreed in WhatsApp", now: NOW, **options)
    Admin::ChangeLesson.call(lesson, by: @sam, now: t(now), reason: reason, **options)
  end

  def refused(lesson, **options) = assert_raises(Admin::Refused) { change(lesson, **options) }.message

  def one_off = @one_off ||= create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"),
                                              location_name: "Condo court, East Coast")

  test "a one-off lesson moves and takes its new length; the coach and the payer are told, without the reason" do
    record = change(one_off, starts_at: t("2026-12-18 09:00"), minutes: 90)

    one_off.reload
    assert_equal [ t("2026-12-18 09:00"), t("2026-12-18 10:30"), 12_000, 1 ],
                 [ one_off.starts_at, one_off.ends_at, one_off.price_cents, one_off.times_rescheduled ]
    assert_equal [ @sam, "this_lesson", "Both agreed in WhatsApp" ], [ record.staff, record.scope, record.reason ]
    assert_equal [ "2026-12-16T10:00:00+08:00", "2026-12-18T09:00:00+08:00" ], [ record.was["starts_at"], record.became["starts_at"] ]

    told = Notification.where(kind: "lesson_changed_by_hicoach", lesson: one_off)
    assert_equal [ users(:daniel), lisa ].map(&:id).sort, told.map(&:user_id).sort
    data = told.first.data
    assert_equal [ "this_lesson", 1, "2026-12-18T09:00:00+08:00", "2026-12-18T10:30:00+08:00", "2026-12-16T10:00:00+08:00" ],
                 data.values_at("scope", "lessons", "starts_at", "ends_at", "was_starts_at")
    assert_not_includes data.to_json, "WhatsApp"
  end

  test "a time the coach isn't free for is refused, in words for staff, and nothing changes" do
    assert_equal "Not changed: Daniel Reyes has another lesson or class then.", refused(one_off, starts_at: t("2026-12-13 08:30"))
    assert_equal "Not changed: Daniel Reyes is on holiday then.", refused(one_off, starts_at: t("2026-12-25 10:00"))
    assert_equal "Pick a time that hasn't passed.", refused(one_off, starts_at: t("2026-12-12 08:00"))
    assert_equal t("2026-12-16 10:00"), one_off.reload.starts_at
    assert_not LessonChange.exists?
    assert_not Notification.exists?(kind: "lesson_changed_by_hicoach")
  end

  test "only a booked lesson that hasn't started, with a reason and something to change" do
    assert_equal "Only a booked lesson that hasn't started can be changed.",
                 refused(lessons(:marcus_today), starts_at: t("2026-12-18 09:00"), now: "2026-12-12 09:30")
    assert_equal "Only a booked lesson that hasn't started can be changed.", refused(lessons(:priya_request), starts_at: t("2026-12-18 09:00"))
    assert_equal "Write why the lesson is changed.", refused(one_off, starts_at: t("2026-12-18 09:00"), reason: " ")
    assert_equal "Change the day, time, length or place.", refused(one_off, minutes: 60)
    assert_equal "Pick a length from the list.", refused(one_off, minutes: 45)
    assert_equal "This lesson isn't part of a running weekly lesson, so only it can be changed.",
                 refused(one_off, starts_at: t("2026-12-18 09:00"), scope: "all_later")
  end

  test "the form's line about a longer lesson says what CardHoldsJob then does when the card says no" do
    with_payments do |fake|
      line = ->(at) { Admin::ChangeLesson.longer_line(one_off.reload, now: t(at)) }
      assert_nil line.(NOW), "no saved card"
      give_card(lisa)
      assert_equal "A longer lesson needs a bigger hold on Lisa Moh's card. If the card says no, the lesson is cancelled.", line.(NOW)
      later = one_off.dup.tap { _1.update!(starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00")) }
      hold = -> { CardHoldsJob.perform_now }
      travel_to(t(NOW), &hold)

      held = "S$80 is held on Lisa Moh's card now. A longer lesson that costs more needs a bigger hold. If the card says no, "
      assert_equal "#{held}the lesson is cancelled.", line.(NOW)
      # From 24 hours before the lesson the coach is asked instead.
      assert_equal "#{held}Daniel Reyes is asked whether to teach it anyway.", line.("2026-12-15 10:00")

      fake.decline_with = "do_not_honor"
      change(later, minutes: 90)
      travel_to(t(NOW), &hold)
      assert_equal [ "cancelled", "failed_hold" ], [ later.reload.status, later.cancellation.reason ]
      change(one_off, minutes: 90, now: "2026-12-15 10:00")
      travel_to(t("2026-12-15 10:00"), &hold)
      assert_equal [ "confirmed", "waiting" ], [ one_off.reload.status, LostHold.find_by!(lesson: one_off).status ]
      assert_equal "A longer lesson needs a bigger hold on Lisa Moh's card. If the card says no, Daniel Reyes is asked whether to teach it anyway.",
                   line.("2026-12-15 10:01")
    end
  end

  test "with credit and no card, the form's line says what can't be held and when CardHoldsJob then cancels the lesson" do
    lisa.update!(airwallex_customer_id: "cus_lisa")
    give_credit(lisa, 90)
    with_payments do
      line = ->(at) { Admin::ChangeLesson.longer_line(one_off.reload, now: t(at)) }
      cant = "Lisa Moh has no card, so the card's part of a longer lesson can't be held: S$40 for 2 h, S$80 for 2 h 30 min and S$120 for 3 h. "
      assert_equal "#{cant}They are asked to add one, and without it the lesson is cancelled on Tue 15 Dec, 10:00 am. A new day or time changes when.", line.(NOW)
      assert_equal "#{cant}The lesson goes ahead, and what isn't paid when it ends is owed. A new day or time can change that.", line.("2026-12-15 10:00")
      assert_equal [ t("2026-12-16 11:00"), 60 ], [ one_off.reload.ends_at, one_off.reserved_credit_minutes ], "asking changes nothing"

      change(one_off, minutes: 90)
      run = ->(at) { travel_to(t(at)) { CardHoldsJob.perform_now } }
      run.("2026-12-15 10:00")
      assert_equal "confirmed", one_off.reload.status, "1 h 30 min isn't in the line: credit pays for it"

      change(one_off, minutes: 120)
      assert_equal 4000, Lessons::Payment.new(one_off.reload, now: t(NOW)).card_cents
      run.("2026-12-15 09:55")
      assert_equal "confirmed", one_off.reload.status
      run.("2026-12-15 10:00")
      assert_equal [ "cancelled", "failed_hold" ], [ one_off.reload.status, one_off.cancellation.reason ]
    end
  end

  test "with no card, whoever pays gets the line, and none when credit pays for every length" do
    batch = give_credit(lisa, 60)
    line = -> { Admin::ChangeLesson.longer_line(one_off.reload, now: t(NOW)) }
    with_payments do
      assert_match(/has no card, .* S\$80 for 2 h,/, line.call, "never set up to pay by card")
      batch.update!(minutes: 180)
      assert_nil line.call, "credit pays for 3 h too"
    end
  end

  test "no line about a longer lesson where it wouldn't be true" do
    give_card(lisa)
    line = -> { Admin::ChangeLesson.longer_line(one_off.reload, now: t(NOW)) }
    assert_nil line.call, "payments are off"
    with_payments do
      assert line.call
      one_off.update!(ends_at: one_off.starts_at + 3.hours)
      assert_nil line.call, "3 h is the longest"
      one_off.update!(ends_at: one_off.starts_at + 1.hour, reserved_credit_minutes: 60)
      assert_nil line.call, "credit pays for all of it"
    end
  end

  test "this lesson of a weekly lesson: only its week moves" do
    change(lessons(:chloe_dec_19), starts_at: t("2026-12-18 11:00"))

    assert_equal t("2026-12-18 11:00"), lessons(:chloe_dec_19).reload.starts_at
    assert_equal t("2027-01-02 11:00"), lessons(:chloe_jan_2).reload.starts_at
    week = SeriesWeek.find_by!(recurring_series: series, usual_starts_at: t("2026-12-19 11:00"))
    assert_equal [ "moved", t("2026-12-18 11:00"), lessons(:chloe_dec_19) ], [ week.status, week.starts_at, week.lesson ]
  end

  test "this and later lessons: every week from this one moves, as an accepted reschedule" do
    record = change(lessons(:chloe_dec_19), starts_at: t("2026-12-18 11:00"), scope: "all_later")

    assert_equal t("2026-12-18 11:00"), lessons(:chloe_dec_19).reload.starts_at
    assert_equal t("2027-01-01 11:00"), lessons(:chloe_jan_2).reload.starts_at
    assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
    request = RescheduleRequest.find_by!(lesson: lessons(:chloe_dec_19))
    assert_equal [ "accepted", "all_later", @sam, @sam ], [ request.status, request.scope, request.requested_by, request.answered_by ]
    assert_equal "all_later", record.scope
    assert_equal [ @sam, @sam ], %i[chloe_dec_19 chloe_jan_2].map { LessonEvent.for(lessons(_1)).find_by!(kind: "moved").user }
    assert_equal 2, Notification.find_by!(user: lisa, kind: "lesson_changed_by_hicoach").data["lessons"]
    shown = Coach::LessonDetails.new(coach_profiles(:daniel), lessons(:chloe_dec_19).reload, now: t(NOW)).call[:reschedule]
    assert_equal [ nil, nil ], shown.values_at(:requested_by_name, :answered_by_name), "the coach isn't shown a staff member's name"
  end

  test "this and later lessons can't move by a week or more, and staff are told what they can do" do
    said = 'This and later lessons can move by less than a week. To move only this one, pick "This lesson only".'
    assert_equal said, refused(lessons(:chloe_dec_19), starts_at: t("2027-01-08 11:00"), scope: "all_later")
    assert_equal said, refused(lessons(:chloe_dec_19), starts_at: t("2026-12-26 11:00"), scope: "all_later")
    assert_equal t("2026-12-19 11:00"), lessons(:chloe_dec_19).reload.starts_at
    assert_not RescheduleRequest.exists?(lesson: lessons(:chloe_dec_19))
  end

  test "this and later lessons take the new length, and weeks made later follow it" do
    change(lessons(:chloe_dec_19), minutes: 90, scope: "all_later")

    assert_equal t("2026-12-19 12:30"), lessons(:chloe_dec_19).reload.ends_at
    assert_equal t("2027-01-02 12:30"), lessons(:chloe_jan_2).reload.ends_at
    assert_equal t("2026-12-12 12:00"), lessons(:chloe_today).reload.ends_at
    assert_equal 90, series.reload.duration_minutes
  end

  test "a longer length that clashes in a later week refuses the whole change" do
    create_confirmed(learner: :priya, starts_at: t("2027-01-02 12:00"), ends_at: t("2027-01-02 13:00"))

    assert_equal "Not changed: on Sat 2 Jan, Daniel Reyes has another lesson or class then.",
                 refused(lessons(:chloe_dec_19), minutes: 90, scope: "all_later")
    assert_equal t("2026-12-19 12:00"), lessons(:chloe_dec_19).reload.ends_at
    assert_equal 60, series.reload.duration_minutes
  end

  # Tom, Chloe's other parent, asks to move the lesson; Lisa pays for it.
  def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: []).tap { |tom| [ lisa, tom ].each { GuardianLink.create!(parent: _1, learner: learners(:chloe)) } }

  # Q28 and P28.
  test "the child's other parent is told as the one who pays is, once" do
    tom
    change(one_off, starts_at: t("2026-12-18 09:00"))
    told = Notification.where(user: tom)
    assert_equal [ "HiCoach changed Chloe's lesson on Wed 16 Dec, 10:00 am: it is now on Fri 18 Dec, 9:00 am." ], told.map { Push::Words.for(_1).body }
    assert_equal told.map { Push::Words.for(_1).body }, Notification.where(user: lisa).map { Push::Words.for(_1).body }
  end

  def ask(lesson, starts_at, by: tom, scope: "this_lesson", **columns)
    RescheduleRequest.create!(lesson: lesson, requested_by: by, scope: scope, new_starts_at: t(starts_at), new_ends_at: t(starts_at) + 1.hour, **columns)
  end

  def accept(request) = Reschedules::Answer.new(request, by: users(:daniel), accept: true, now: t(NOW)).call

  test "a new time or length closes a waiting request to move the lesson, tells both sides and whoever asked, and stays" do
    request = ask(one_off, "2026-12-17 10:00")
    change(one_off, minutes: 120)

    assert_equal "withdrawn", request.reload.status
    assert_equal "not_waiting", assert_raises(Requests::Refused) { accept(request) }.code
    assert_equal [ t("2026-12-16 10:00"), t("2026-12-16 12:00"), 16_000 ], [ one_off.reload.starts_at, one_off.ends_at, one_off.price_cents ]
    told = Notification.where(lesson: one_off)
    assert_equal [ [ "lesson_changed_by_hicoach" ], [ users(:daniel), lisa, tom ].to_set ], [ told.map(&:kind).uniq, told.map(&:user).to_set ]
    assert_equal "HiCoach changed Chloe's lesson on Wed 16 Dec, 10:00 am: it is now 2 h long. The request to move it is closed.",
                 Push::Words.for(told.find_by!(user: tom)).body

    # Moved to the very time that was asked for: still closed, not declined as taken by someone else.
    coachs = ask(one_off, "2026-12-18 09:00", by: users(:daniel))
    change(one_off, starts_at: t("2026-12-18 09:00"))
    assert_equal "withdrawn", coachs.reload.status
    assert_not Notification.exists?(kind: %w[time_taken reschedule_declined reschedule_withdrawn])
  end

  # A lesson of S$70 became S$105 with a notice that said only how long it is (a month's notices, 24 Dec 2026).
  test "another length says to whoever pays, and nobody else, how the lesson is now paid for" do
    said = ->(user) { Push::Words.for(Notification.where(lesson: one_off, user: user).order(:created_at).last).body }
    with_payments do
      give_card(lisa)
      ask(one_off, "2026-12-17 10:00")
      change(one_off, minutes: 90)
      assert_equal "HiCoach changed Chloe's lesson on Wed 16 Dec, 10:00 am: it is now 1 h 30 min long. S$120 is charged to your card when it ends. " \
                   "The request to move it is closed.", said.(lisa)
      [ tom, users(:daniel) ].each { assert_no_match(/S\$/, said.(_1)) }

      travel_to(t(NOW)) { give_credit(lisa, 60) }
      change(one_off, minutes: 120)
      assert_equal "HiCoach changed Chloe's lesson on Wed 16 Dec, 10:00 am: it is now 2 h long. " \
                   "Your 1 h of credit pays for part of it, and S$80 is charged to your card when it ends.", said.(lisa)

      change(one_off, starts_at: t("2026-12-18 09:00"))
      assert_no_match(/S\$/, said.(lisa), "only the day changed")
    end
  end

  test "with no card saved, another length says that a card is missing, not that it is charged" do
    said = -> { Push::Words.for(Notification.where(lesson: one_off, user: lisa).order(:created_at).last).body }
    none = "You have no card saved: add one in Account, Your card."
    with_payments do
      change(one_off, minutes: 90)
      assert_equal "HiCoach changed Chloe's lesson on Wed 16 Dec, 10:00 am: it is now 1 h 30 min long. S$120 is to be paid by card. #{none}", said.()

      travel_to(t(NOW)) { give_credit(lisa, 60) }
      change(one_off, minutes: 120)
      assert_includes said.(), "Your 1 h of credit pays for part of it, and S$80 is to be paid by card. #{none}"

      change(one_off, minutes: 60)
      assert_equal "Your 1 h of credit pays for it.", said.().split("long. ").last
    end
  end

  test "a new place, or a change that is refused, leaves a waiting request as it is" do
    request = ask(one_off, "2026-12-17 10:00")
    with_places { change(one_off, place_ticket: Places::Ticket.for(Places.suggest("kallang tennis").first), place_session: "typing-1") }
    refused(one_off, starts_at: t("2026-12-13 08:30"))
    assert_equal "waiting", request.reload.status
    assert_not_includes Push::Words.for(Notification.find_by!(user: lisa, kind: "lesson_changed_by_hicoach")).body, "request"
  end

  test "this and later lessons close every request that would change them; this lesson only closes its own" do
    earlier = ask(lessons(:chloe_today), "2026-12-12 15:00", scope: "all_later")
    before = ask(lessons(:chloe_today), "2026-12-12 16:00", scope: "until", until_on: Date.new(2026, 12, 12))
    later = ask(lessons(:chloe_jan_2), "2027-01-03 11:00")
    change(lessons(:chloe_dec_19), minutes: 90)
    assert_equal %w[waiting waiting waiting], [ earlier, before, later ].map { _1.reload.status }

    change(lessons(:chloe_dec_19), starts_at: t("2026-12-18 11:00"), scope: "all_later")
    assert_equal %w[withdrawn waiting withdrawn], [ earlier, before, later ].map { _1.reload.status }
    assert_match(/The later lessons change with it\. The requests to move them are closed\.\z/,
                 Push::Words.for(Notification.where(user: tom, kind: "lesson_changed_by_hicoach").order(:created_at).last).body)
  end

  test "a place picked on the map is saved with its distance charge worked out again" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    coach_profiles(:daniel).update!(trips_start_from: "1 Home Rd", trips_start_place: home)
    one_off.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ])
    with_places do
      with_trips do
        ticket = Places::Ticket.for(Places.suggest("kallang tennis").first)
        change(one_off, place_ticket: ticket, place_session: "typing-1", location_detail: "Court 3")
      end
    end

    one_off.reload
    assert_equal [ "Kallang Tennis Centre", "Court 3", 3000 ], [ one_off.location_name, one_off.location_detail, one_off.surcharge_cents ]
    assert_equal t("2026-12-16 10:00"), one_off.starts_at
    assert_equal "Kallang Tennis Centre", Notification.find_by!(user: lisa, kind: "lesson_changed_by_hicoach").data["location_name"]
    told = ->(user) { Push::Words.for(Notification.where(user: user).sole).body }
    assert_equal "HiCoach changed Chloe's lesson on Wed 16 Dec, 10:00 am: it is now at Kallang Tennis Centre · Court 3. " \
                 "The distance charge is now S$30.", told.(lisa), "one notice, with the place and the charge"
    assert_equal "HiCoach changed the lesson with Chloe on Wed 16 Dec, 10:00 am: it is now at Kallang Tennis Centre · Court 3.",
                 told.(coach_profiles(:daniel).user), "the charge is told to whoever pays"
  end

  test "a place for a lesson booked with no distance charge is saved while Google can't measure trips, whatever the coach charges now" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    coach_profiles(:daniel).update!(trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ])
    with_places do
      with_trips do |trips|
        trips.down = true
        change(one_off, place_ticket: Places::Ticket.for(Places.suggest("kallang tennis").first), place_session: "typing-1")
      end
    end
    assert_equal [ "Kallang Tennis Centre", 0 ], [ one_off.reload.location_name, one_off.surcharge_cents ]
  end

  test "another court at the same place is told to the coach and the payer, naming it" do
    with_places do
      pick = -> { Places::Ticket.for(Places.suggest("kallang tennis").first) }
      change(one_off, place_ticket: pick.call, place_session: "typing-1", location_detail: "Court 2")
      Notification.where(kind: "lesson_changed_by_hicoach").delete_all
      change(one_off.reload, place_ticket: pick.call, place_session: "typing-2", location_detail: "Court 3")
    end

    [ lisa, coach_profiles(:daniel).user ].each do |user|
      notice = Notification.find_by!(user: user, kind: "lesson_changed_by_hicoach")
      assert_match(/: it is now at Kallang Tennis Centre · Court 3\.\z/, Push::Words.for(notice).body)
    end
  end

  # Sat 12 Dec, 8:45 am. The lesson of Wed 16 Dec, 10 am goes to that evening, 8 pm: its card had to be there on Fri at 8 pm.
  TONIGHT = "2026-12-12 20:00"
  ANYWAY = "For this new time that had to be put right by Fri 11 Dec, 8:00 pm, so HiCoach cancels the lesson at its next check of the cards, normally within 5 minutes. " \
           "Ask Lisa to %s first, or pick a later time. To change it anyway, press 'Change the lesson' again."

  # Staff are asked, nothing has changed, and what they read is true: pressed again, the next run cancels the lesson.
  def assert_asked_first(problem, first)
    asked = assert_raises(Admin::ChangeLesson::TooLate) { change(one_off, starts_at: t(TONIGHT)) }
    assert_equal "Nothing is changed yet. #{problem} #{format(ANYWAY, first)}", asked.message
    assert_equal [ t("2026-12-16 10:00"), 0 ], [ one_off.reload.starts_at, one_off.times_rescheduled ]
    assert_not LessonChange.exists?
    assert_not Notification.exists?(kind: "lesson_changed_by_hicoach")

    assert_raises(Admin::ChangeLesson::TooLate, "another time is asked about again") { change(one_off, starts_at: t("2026-12-12 20:30"), known: asked.known) }
    change(one_off, starts_at: t(TONIGHT), known: asked.known)
    hold_cards
    assert_equal [ t(TONIGHT), "cancelled", "failed_hold" ], [ one_off.reload.starts_at, one_off.status, one_off.cancellation.reason ]
  end

  def hold_cards(at = "2026-12-12 08:50") = travel_to(t(at)) { CardHoldsJob.perform_now }

  # Changed at the first press, and the next run leaves it booked.
  def assert_not_asked
    change(one_off, starts_at: t(TONIGHT))
    hold_cards
    assert_equal [ t(TONIGHT), "confirmed" ], [ one_off.reload.starts_at, one_off.status ]
  end

  test "moved to a time the card had to be there for, with no card: staff read first that it is cancelled" do
    lisa.update!(airwallex_customer_id: "cus_lisa")
    with_payments { assert_asked_first("Lisa Moh has no card that works, and S$80 of this lesson is paid by card.", "add a card") }
  end

  test "the same when credit pays for the lesson and the card only for the distance" do
    lisa.update!(airwallex_customer_id: "cus_lisa")
    give_credit(lisa, 60)
    one_off.update!(surcharge_cents: 3000, surcharge_km: 5)
    with_payments { assert_asked_first("Lisa Moh has no card that works, and S$30 of this lesson is paid by card.", "add a card") }
  end

  test "the same when the bank still waits for whoever pays to approve it" do
    give_card(lisa)
    one_off
    with_payments do |bank|
      bank.needs_action = true
      hold_cards("2026-12-11 08:00")
      assert_equal "needs_action", one_off.card_payments.sole.status
      assert_asked_first("Lisa Moh still has to approve the S$80 for this lesson with their bank.", "approve it")
    end
  end

  test "the same when a card from the old app was declined for it" do
    card = give_card(lisa)
    V1Import.create!(v1_table: "payment_methods", v1_id: SecureRandom.uuid, v2_table: "payment_cards", v2_id: card.id, created_at: t("2026-12-10 08:00"))
    one_off
    with_payments do |bank|
      bank.decline_with = "insufficient_funds"
      hold_cards("2026-12-12 08:00")
      assert_equal [ "confirmed", "failed" ], [ one_off.reload.status, one_off.card_payments.sole.status ]
      assert_asked_first("Lisa Moh's card was declined for the S$80 this lesson costs it.", "add another card")
    end
  end

  test "the same for this and later lessons, when the first of them comes that soon" do
    lisa.update!(airwallex_customer_id: "cus_lisa")
    week = lessons(:chloe_dec_19).tap { _1.update!(reserved_credit_minutes: 0) }
    with_payments do
      move = { scope: "all_later", starts_at: t("2026-12-14 20:00"), now: "2026-12-14 08:45" }
      asked = assert_raises(Admin::ChangeLesson::TooLate) { change(week, **move) }
      assert_equal t("2026-12-19 11:00"), week.reload.starts_at
      assert_equal "active", series.reload.status

      change(week, **move, known: asked.known)
      hold_cards("2026-12-14 08:50")
      assert_equal [ t("2026-12-14 20:00"), "cancelled" ], [ week.reload.starts_at, week.status ]
    end
  end

  test "nobody is asked when the lesson stays: a card that works, or money held already" do
    give_card(lisa)
    with_payments do
      assert_not_asked
      assert one_off.card_payments.sole.held?
      change(one_off, starts_at: t("2026-12-12 21:00"))
      assert_equal t("2026-12-12 21:00"), one_off.reload.starts_at
    end
  end

  test "nor when credit pays for all of it, or there is time to add a card" do
    lisa.update!(airwallex_customer_id: "cus_lisa")
    with_payments do
      change(one_off, starts_at: t("2026-12-14 10:00"))
      assert_equal t("2026-12-14 10:00"), one_off.reload.starts_at, "until Sun 13 Dec, 10 am"
      give_credit(lisa, 60)
      assert_not_asked
    end
  end

  test "nor a lesson that is taught and owed because staff made it longer" do
    lisa.update!(airwallex_customer_id: "cus_lisa")
    give_credit(lisa, 60)
    with_payments do
      assert_equal 0, Lessons::Payment.new(one_off.reload, now: t(NOW)).card_cents
      change(one_off, minutes: 90, starts_at: t(TONIGHT))
      hold_cards
      assert_equal [ "confirmed", 4000 ], [ one_off.reload.status, Lessons::Payment.new(one_off, now: t(NOW)).card_cents ]
    end
  end

  test "nor a week of a weekly lesson that goes out as a link" do
    lisa.update!(airwallex_customer_id: "cus_lisa")
    series.update!(coach_confirmed_at: t("2026-12-01 09:00"))
    with_payments do
      week = lessons(:chloe_dec_19).tap { _1.update!(reserved_credit_minutes: 0) }
      change(week, starts_at: t(TONIGHT))
      hold_cards
      assert_equal [ t(TONIGHT), "waiting_for_student" ], [ week.reload.starts_at, week.status ]
    end
  end
end
