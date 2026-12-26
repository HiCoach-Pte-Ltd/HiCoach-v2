require "test_helper"

# An old student's second, empty account gives its email and sign-in to the first one (P49).
class Admin::OldAccountsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    @sam = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: %w[admin])
    StaffMember.create!(email: @sam.email, user: @sam, approves_payouts: true)
    @lisa = users(:lisa)
    @new = User.create!(email: "lisa.new@example.sg", name: "Lisa", google_uid: "google-new", roles: %w[student])
    Learner.create!(user: @new, name: "Lisa")
  end

  def start(email: @new.email, first: @lisa, by: @sam) = Admin::OldAccounts.start!(first, email:, by:, now: Time.current)
  def move(join, by: @sam) = Admin::OldAccounts.move!(join, by:, now: Time.current)
  def refused(...) = assert_raises(Admin::Refused, ...)
  def mailed_code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]

  def ready
    join = nil
    perform_enqueued_jobs { join = start }
    assert Identity::OldAccountCode.finish(join, mailed_code)
    join.reload
  end

  # Every row that holds money, credit or a lesson, as the database has it.
  def money_rows
    [ Lesson, CreditBatch, CreditUse, PackagePurchase, CardPayment, UnpaidCharge, CoachEarning, Withdrawal, Payout, RecurringSeries, GroupClassPlace, GuardianLink, CoachStudent ]
      .to_h { |model| [ model.name, model.order(:id).map(&:attributes) ] }
  end

  test "the first account opens with the new email, and no lesson, credit or payment row changes" do
    give_credit(@lisa, 180, coach_profile: users(:daniel).coach_profile)
    give_card(@lisa)
    before = money_rows
    @lisa.update_columns(google_uid: "google-old", v1_google_uid: "google-old", v1_apple_uid: "apple-old")
    @lisa.calendar_connections.destroy_all
    old_email = @lisa.email
    join = ready
    assert_equal [ old_email ], ActionMailer::Base.deliveries.last.to

    assert_emails(2) { perform_enqueued_jobs { move(join) } }

    assert_equal before, money_rows
    told, arrived = ActionMailer::Base.deliveries.last(2)
    assert_equal [ [ old_email ], "Your HiCoach account opens with your new email now" ], [ told.to, told.subject ]
    assert_not_includes told.to_s, "lisa.new@example.sg"
    assert_equal [ "lisa.new@example.sg" ], arrived.to
    assert_match "sign in to HiCoach again", arrived.text_part.body.to_s
    assert_no_match "Calendar", arrived.text_part.body.to_s
    assert_equal [ @sam, @sam ], [ join.reload.started_by, join.ended_by ]
    @lisa.reload
    assert_equal [ "lisa.new@example.sg", "google-new", nil, nil, nil ], @lisa.values_at(:email, :google_uid, :encrypted_password, :v1_google_uid, :v1_apple_uid)
    assert_equal "active", @lisa.payment_cards.sole.status
    assert_equal [ old_email, nil ], [ @new.reload.email, @new.encrypted_password ]
    assert Identity::Access.closed?(@new)
    assert_equal @lisa, Identity::SocialLogin.google({ uid: "google-new", email: "lisa.new@example.sg", name: "Lisa", hd: nil })
    assert_nil Identity::PasswordLogin.call(email: "lisa.new@example.sg", password: "correct-horse")
  end

  { "" => nil, ", also when that fails" => ->(*) { raise "Google is down" } }.each do |how, broken|
    test "the earlier sign-in's Google Calendar is disconnected#{how}, and the email says so" do
      assert_equal 1, @lisa.calendar_connections.google.count
      join = ready
      go = -> { perform_enqueued_jobs { move(join) } }
      broken ? GoogleCalendar::Disconnect.stub(:new, broken) { go.call } : go.call
      assert_empty @lisa.reload.calendar_connections
      assert_match "Google Calendar was disconnected", ActionMailer::Base.deliveries.last.text_part.body.to_s
    end
  end

  # Each old way in, as Google or Apple says it: the id, and an email that isn't always the account's.
  { "the Google account it had" => [ :google, "g-old", { google_uid: "g-old" }, { email: "lisa.other@gmail.com" } ],
    "Google with the old email, never used here before" => [ :google, "g-first-time", {}, {} ],
    "Google that doesn't vouch for the old email" => [ :google, "g-first-time", {}, { hd: nil } ],
    "the Google account the old app knew" => [ :google, "g-v1", { v1_google_uid: "g-v1" }, { email: "lisa.other@gmail.com" } ],
    "the Apple account it had" => [ :apple, "a-old", { apple_uid: "a-old" }, { email: nil } ],
    "the Apple account the old app knew" => [ :apple, "a-v1", { v1_apple_uid: "a-v1" }, { email: "hidden@privaterelay.appleid.com" } ] }.each do |what, (provider, uid, had, says)|
    test "after the move, #{what} is told which way opens the account now, a year later too, and no new account is made" do
      @lisa.update_columns(google_uid: nil, **had)
      claims = { uid:, email: @lisa.email, name: "Lisa", hd: "example.sg", **says }
      move(ready)
      travel 13.months
      Retention.clear_old!
      Identity::CloseAccount.sweep(now: Time.current)
      assert_no_difference "User.count" do
        said = assert_raises(Identity::Access::Refused) { provider == :google ? Identity::SocialLogin.google(claims) : Identity::SocialLogin.apple(claims, name: "Lisa") }
        assert_equal "Your lessons and credit are on your account with the email l...@example.sg now. Sign in with Google there.", said.message
      end
    end
  end

  test "once that account is closed too, the old sign-in only hears that it is closed" do
    @lisa.update_columns(google_uid: "g-old")
    move(ready)
    @lisa.reload.update_columns(closed_at: Time.current)
    assert_equal Identity::Access::CLOSED, Identity::Access.sentence(@new.reload)
  end

  IDS = %w[google_uid apple_uid v1_google_uid v1_apple_uid].freeze

  test "only an account joined this way keeps its old Google and Apple ids, nobody is shown them, and nothing else is kept" do
    @lisa.update_columns(google_uid: "g-old", apple_uid: "a-old", v1_google_uid: "g-v1", v1_apple_uid: "a-v1")
    other = User.create!(email: "ann@example.sg", name: "Ann", google_uid: "g-ann", closed_at: Time.current)
    move(ready)
    @new.update_columns(whatsapp_number: "+6591234567")
    Identity::CloseAccount.sweep(now: Time.current)
    assert_equal %w[g-old a-old g-v1 a-v1], @new.reload.values_at(*IDS)
    assert_equal [ nil, nil ], @new.values_at(:encrypted_password, :whatsapp_number)
    assert_nil other.reload.google_uid
    assert_nil Admin::SignIns.ways_line(@new)
    assert_no_match(/g-old|a-old|g-v1|a-v1/, Admin::DataCopy.new(@new, now: Time.current).sections.to_s)
  end

  test "the ids go in the same moment as the account they point at closes" do
    @lisa.update_columns(google_uid: "g-old", apple_uid: "a-old")
    move(ready)
    @lisa.reload
    closing = Identity::CloseAccount.new(@lisa)
    closing.stub(:clear?, true) { closing.close!("CLOSE") }
    assert Identity::Access.closed?(@lisa.reload)
    assert_equal [ nil ] * 4, @new.reload.values_at(*IDS)
  end

  test "switched off by staff and closed 3 years later: the ids go, and the old email starts no new account" do
    @lisa.update_columns(google_uid: "g-old")
    move(ready)
    @lisa.reload.update_columns(switched_off_at: 3.years.ago, closed_at: Time.current)
    Identity::CloseAccount.sweep(now: Time.current)
    assert_nil @new.reload.google_uid
    assert_no_difference "User.count" do
      assert_raises(Identity::Access::Refused) { Identity::SocialLogin.google({ uid: "g-old", email: @new.email, name: "Lisa", hd: "example.sg" }, adult: true) }
    end
  end

  test "once that account is closed by its person, the old sign-in is forgotten and may start again, as after any closing" do
    @lisa.update_columns(google_uid: "g-old")
    move(ready)
    @lisa.reload.update_columns(closed_at: Time.current)
    Identity::CloseAccount.sweep(now: Time.current)
    assert_nil @new.reload.google_uid
    fresh = Identity::SocialLogin.google({ uid: "g-old", email: @new.email, name: "Lisa", hd: "example.sg" }, adult: true)
    assert_not_includes [ @lisa, @new ], fresh
  end

  test "the code's email shows the new address in part, so somebody it isn't for can tell" do
    perform_enqueued_jobs { start }
    body = ActionMailer::Base.deliveries.last.text_part.body.to_s
    assert_match "l...@example.sg", body
    assert_no_match "lisa.new", body
  end

  test "Apple's tokens go with the sign-in they are for" do
    AppleLink.create!(user: @lisa, client_id: "com.app.hiCoach", refresh_token: "old")
    AppleLink.create!(user: @new, client_id: "com.app.hiCoach", refresh_token: "new")
    move(ready)
    assert_equal [ "new", "old" ], [ @lisa, @new ].map { AppleLink.find_by(user: _1).refresh_token }
  end

  test "a stranger who holds only the second account gets nowhere without the old inbox" do
    join = nil
    perform_enqueued_jobs { join = start }
    assert_equal [ @lisa.email ], ActionMailer::Base.deliveries.sole.to
    # A code of another kind for either address isn't this code.
    [ @new, @lisa ].each { EmailCodes.send_to(_1.email, purpose: "password_reset", name: "Lisa") }
    codes = ActionMailer::Base.deliveries.last(2).map { _1.text_part.body.to_s[/^\d{8}$/] }
    codes.each { assert_not Identity::OldAccountCode.finish(join, _1) }

    refused { move(join.reload) }
    assert_equal users(:lisa).email, @lisa.reload.email
    assert_not_equal @lisa, Identity::SocialLogin.google({ uid: "google-new", email: "lisa.new@example.sg", name: "Lisa", hd: nil })
    assert_nil AccountJoin.waiting_for(users(:marcus)), "nobody else has a page to type it on"
  end

  test "both are signed out everywhere, and a card saved on the empty account is removed" do
    card = give_card(@new)
    [ @lisa, @new ].each { AllowlistedJwt.create!(user: _1, jti: SecureRandom.uuid, exp: 1.day.from_now) }
    with_payments { move(ready) }

    assert_empty AllowlistedJwt.where(user: [ @lisa, @new ])
    assert @lisa.reload.sign_ins_ended_at
    assert_equal "disabled", card.reload.status
  end

  test "nothing moves before the code is typed, after five wrong ones, once it is stopped, or after 7 days" do
    join = nil
    perform_enqueued_jobs { join = start }
    assert_equal "The student hasn't typed the code yet.", refused { move(join) }.message
    right = mailed_code
    wrong = right == "11111111" ? "22222222" : "11111111"
    5.times { assert_not Identity::OldAccountCode.finish(join, wrong) }
    assert_not Identity::OldAccountCode.finish(join, right)

    join = ready
    Admin::OldAccounts.stop!(join, by: @sam, now: Time.current)
    refused { move(join) }

    perform_enqueued_jobs { join = start }
    Admin::OldAccounts.stop!(join, by: @sam, now: Time.current)
    assert_not Identity::OldAccountCode.finish(join, mailed_code), "a right code, typed once it was stopped"

    late = ready
    travel 8.days
    refused { move(late) }
    assert_equal "lisa.new@example.sg", @new.reload.email
  end

  test "only somebody who approves payouts starts, moves or stops one" do
    join = ready
    StaffMember.find_by!(user: @sam).update!(approves_payouts: false)
    [ -> { start }, -> { move(join) }, -> { Admin::OldAccounts.stop!(join, by: @sam, now: Time.current) } ].each do |step|
      assert_match "approves payouts", refused { step.call }.message
    end
  end

  test "a second account with something of its own is refused, also when it came after the code" do
    join = ready
    give_credit(@new, 60, coach_profile: users(:daniel).coach_profile)
    assert_match "isn't empty: it has credit or a package", refused { move(join) }.message
    CreditBatch.where(payer: @new).delete_all
    code = PromoCode.create!(code: "WELCOME", percent_off: 10, created_by: @sam)
    PromoCodeUse.insert!({ promo_code_id: code.id, user_id: @new.id })
    assert_match "a promo code", refused { move(join) }.message
    refused { start }
    assert_not Identity::Access.closed?(@new.reload)
  end

  test "refused: the same account, no such account, a coach's, staff's, and one that is closed or switched off" do
    assert_match "own email", refused { start(email: @lisa.email) }.message
    assert_match "No account has that email", refused { start(email: "nobody@example.sg") }.message
    assert_match "a coach's page", refused { start(email: users(:daniel).email) }.message
    assert_match "a coach's or staff's", refused { start(first: users(:daniel)) }.message
    StaffMember.create!(email: "kim@hicoach.app")
    User.create!(email: "kim@hicoach.app", name: "Kim")
    assert_match "staff list", refused { start(email: "kim@hicoach.app") }.message
    @new.update_columns(switched_off_at: Time.current)
    assert_match "is switched off", refused { start }.message
  end

  test "when the account has its old email again, the old Google opens it again" do
    old_email = @lisa.email
    @lisa.update_columns(google_uid: "g-old")
    move(ready)
    @lisa.reload.update_columns(email: old_email, google_uid: nil)
    assert_equal @lisa, Identity::SocialLogin.google({ uid: "g-old", email: old_email, name: "Lisa", hd: "example.sg" })
    assert_equal [ "g-old", nil ], [ @lisa.reload.google_uid, @new.reload.google_uid ]
  end

  test "an account joined to one that is joined on in its turn says where the lessons are now" do
    earlier = User.create!(email: "lisa.first@example.sg", name: "Lisa", closed_at: 1.day.ago, google_uid: "g-first")
    AccountJoin.create!(first: @new, second: earlier, started_by: @sam, moved_at: 1.day.ago, created_at: 1.day.ago)
    move(ready)
    assert_equal @lisa, AccountJoin.into(earlier)
    assert_match "Sign in with Google there.", assert_raises(Identity::Access::Refused) {
      Identity::SocialLogin.google({ uid: "g-first", email: earlier.email, name: "Lisa", hd: "example.sg" })
    }.message
  end

  test "with no way in left on that account, the old sign-in is told to write to HiCoach" do
    move(ready)
    @lisa.reload.update_columns(google_uid: nil, apple_uid: nil, encrypted_password: nil)
    assert_equal "Your lessons and credit are on your account with the email l...@example.sg now. Write to hello@hicoach.app if you can't get in.",
                 Identity::Access.sentence(@new.reload)
  end

  test "with a password on that account, the old sign-in reads how to get a new one" do
    move(ready)
    @lisa.reload.update!(password: "correct-horse")
    assert_match(/Sign in with Google or your password there\. Press "Forgot password\?" if you don't know it\.\z/, Identity::Access.sentence(@new.reload))
  end

  test "a name staff corrected leaves the second account empty, and a time it was switched off doesn't" do
    Admin::Names.correct(@new, name: "Lisa Moh", reason: "Asked", by: @sam, now: Time.current)
    join = ready
    switched = AccountSwitch.create!(user: @new, staff: @sam, action: "switched_off", created_at: 1.day.ago)
    assert_match "a time it was switched off", refused { move(join) }.message
    switched.destroy!
    move(join)
    assert_equal "lisa.new@example.sg", @lisa.reload.email
  end

  test "the warning that an unused account closes counts no more: it went to the old email" do
    @lisa.update_columns(last_seen_at: 4.years.ago, inactive_told_at: 29.days.ago)
    move(ready)
    assert_not Identity::Inactive.told?(@lisa.reload)
  end

  test "the open account is found, not a closed one with the same email" do
    @new.update_columns(closed_at: 1.day.ago)
    fresh = User.create!(email: @new.email, name: "Lisa")
    assert_equal fresh, start.second
  end

  # A new table that points at a person has to be put in one of the two lists, or it could be lost with the empty account.
  test "every place that points at a person or a learner is looked at, or named as something that may be left" do
    known = Admin::OldAccounts::OWN.values.flatten + Admin::OldAccounts::LEFT
    links = ActiveRecord::Base.connection.then do |db|
      db.tables.flat_map { |table| db.foreign_keys(table).select { %w[users learners].include?(_1.to_table) }.map { "#{table}.#{_1.column}" } }
    end
    assert_empty known - links
    # Whoever did something to a lesson, a class or an account that is looked at already, or staff.
    assert_empty (links - known).grep_v(/(_by_id|staff_id)\z/)
  end
end
