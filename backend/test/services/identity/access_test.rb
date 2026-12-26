require "test_helper"

# The one rule for a switched-off account (spec, "Accounts that are switched off"), and each way of
# signing in asked through it.
class Identity::AccessTest < ActiveSupport::TestCase
  test "the name sent with a first Apple sign-in is tidied and kept to a name's length; anything but text is left out" do
    named = ->(name, uid) { Identity::SocialLogin.apple({ uid: uid, email: "#{uid}@example.sg" }, name: name, adult: true).name }
    assert_equal "Mei Tan", named.call("  Mei \n Tan ", "a-mei")
    assert_equal User::NAME_MAX, named.call("x" * 5000, "a-long").length
    assert_equal "a-odd", named.call({ "first" => "Mei" }, "a-odd")
  end

  include ActiveJob::TestHelper

  SENTENCE = "This account has been switched off. Write to hello@hicoach.app if you think this is a mistake.".freeze

  setup { ActionMailer::Base.deliveries.clear }

  def switch_off(user) = user.tap { _1.update_columns(switched_off_at: Time.current) }

  def assert_switched_off(&)
    error = assert_raises(Identity::Access::Refused, &)
    assert_equal [ "account_switched_off", SENTENCE ], [ error.code, error.message ]
  end

  # Sends a code as the jobs do, and reads it from the email.
  def emailed_code(user, purpose)
    EmailCodes.send_to(user.email, purpose: purpose, name: "Tom")
    ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]
  end

  test "an open account passes, a switched-off one is refused, and switched on again it passes" do
    lisa = users(:lisa)
    assert_not Identity::Access.refused?(lisa)
    assert_equal lisa, Identity::Access.check!(lisa)

    switch_off(lisa)
    assert Identity::Access.refused?(lisa)
    assert_switched_off { Identity::Access.check!(lisa) }

    lisa.update_columns(switched_off_at: nil)
    assert_equal lisa, Identity::Access.check!(lisa)
  end

  test "a chat is closed both ways while one side is switched off: the student is told about the coach, the coach about the person, and staff can still write" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    post = ->(sender, as) { Chat::Post.new(chat, sender: users(sender), as: as, text: "Hello").call }
    said = ->(sender, as) { assert_raises(Requests::Refused) { post.(sender, as) }.then { [ _1.code, _1.message ] } }

    switch_off(users(:daniel))
    assert_equal [ "coach_off", "This coach isn't taking bookings on HiCoach right now." ], said.(:lisa, "student")
    assert_equal "staff", post.(:marcus, "staff").sent_by

    users(:daniel).update_columns(switched_off_at: nil)
    switch_off(users(:lisa))
    assert_equal [ "person_switched_off", "This person's account is switched off." ], said.(:daniel, "coach")
    assert_equal 1, chat.messages.count

    users(:lisa).update_columns(switched_off_at: nil)
    assert_equal "coach", post.(:daniel, "coach").sent_by
  end

  test "the right password of a switched-off account is refused with the sentence; a wrong one is only wrong" do
    lisa = switch_off(users(:lisa))

    assert_switched_off { Identity::PasswordLogin.call(email: lisa.email, password: "correct-horse") }
    assert_nil Identity::PasswordLogin.call(email: lisa.email, password: "not-her-password")
  end

  test "Google or Apple already linked to a switched-off account is refused" do
    lisa = switch_off(users(:lisa))
    lisa.update_columns(google_uid: "g-lisa", apple_uid: "a-lisa")

    assert_switched_off { Identity::SocialLogin.google({ uid: "g-lisa", email: lisa.email, name: "Lisa", hd: nil }) }
    assert_switched_off { Identity::SocialLogin.apple({ uid: "a-lisa", email: nil }, name: nil) }
  end

  test "a new Google or Apple sign-in with a switched-off account's email is refused: nothing is linked and no second account is made" do
    priya = switch_off(users(:priya))

    assert_no_difference("User.count") do
      # Google vouches for the inbox here (a Workspace account), so the checked sign-in is proof.
      assert_switched_off { Identity::SocialLogin.google({ uid: "g-new", email: "Priya@Example.sg", name: "Priya", hd: "example.sg" }) }
      assert_switched_off { Identity::SocialLogin.apple({ uid: "a-new", email: priya.email }, name: "Priya") }
    end
    assert_equal [ nil, nil ], priya.reload.values_at(:google_uid, :apple_uid)
  end

  test "where Google doesn't vouch for the inbox, a switched-off account is asked for its password like any other" do
    lisa = switch_off(users(:lisa))
    google = { uid: "g-new", email: "lisa.moh@example.sg", name: "Lisa", hd: nil }

    assert_raises(Identity::SocialLogin::PasswordNeeded) { Identity::SocialLogin.google(google) }
    assert_raises(Identity::SocialLogin::WrongPassword) { Identity::SocialLogin.google(google, password: "not-her-password") }
    assert_switched_off { Identity::SocialLogin.google(google, password: "correct-horse") }
    assert_nil lisa.reload.google_uid
  end

  test "a Google id kept from v1 for a switched-off account is refused at once: no code is offered or sent" do
    tom = switch_off(User.create!(email: "tom@oldclub.example", name: "Tom Lee", v1_google_uid: "g-tom"))

    assert_no_difference("User.count") do
      assert_switched_off { Identity::SocialLogin.google({ uid: "g-tom", email: "tom.lee@newmail.example", name: "Tom", hd: nil }) }
    end
    assert_nil tom.reload.google_uid
  end

  test "a sign-in that was waiting for its code ends when the account is switched off" do
    tom = User.create!(email: "tom@oldclub.example", name: "Tom Lee", v1_google_uid: "g-tom")
    note = Identity::SignInCode.seal("google", "g-tom", tom)
    pending = Identity::SignInCode.open(note)
    code = emailed_code(tom, pending.purpose)
    switch_off(tom)

    assert_nil Identity::SignInCode.open(note)
    # The code that was right is refused too, and nothing is linked.
    error = assert_raises(Identity::SignInCode::Refused) { Identity::SignInCode.finish(pending, code: code) }
    assert_equal "sign_in_again", error.code
    assert_nil tom.reload.google_uid
    # Asked for again by a job that was already queued: nothing is sent.
    ActionMailer::Base.deliveries.clear
    Identity::SignInCode.send_code(tom.id, "google")
    assert_empty ActionMailer::Base.deliveries
  end

  test "forgotten password sends a switched-off account nothing" do
    lisa = switch_off(users(:lisa))

    Identity::PasswordReset.send_code(lisa.email)

    assert_empty ActionMailer::Base.deliveries
  end

  test "the account's email is changed in the same moment: neither a reset code nor a first Google sign-in opens it" do
    lisa = users(:lisa)
    email = lisa.email
    code = emailed_code(lisa, Identity::PasswordReset::PURPOSE)
    before = lisa.reload.encrypted_password
    find = Identity::Access.method(:by_email)
    taken = lambda do |asked|
      find.call(asked)&.tap { |found| User.where(id: found.id).update_all(email: "may@example.sg") }
    end
    Identity::Access.stub(:by_email, taken) do
      assert_raises(Identity::PasswordReset::Refused) { Identity::PasswordReset.finish(email: email, code: code, password: "new-horse-battery", place: "app") }
      User.where(id: lisa.id).update_all(email: email)
      assert_raises(Identity::InvalidToken) { Identity::SocialLogin.google({ uid: "g-new", email: email, name: "Lisa", hd: "example.sg" }, adult: true) }
    end
    assert_equal [ before, nil ], lisa.reload.values_at(:encrypted_password, :google_uid)
  end

  test "a reset code sent before the account was switched off sets no password" do
    lisa = users(:lisa)
    code = emailed_code(lisa, Identity::PasswordReset::PURPOSE)
    switch_off(lisa)
    before = lisa.reload.encrypted_password
    ActionMailer::Base.deliveries.clear

    perform_enqueued_jobs do
      assert_switched_off { Identity::PasswordReset.finish(email: lisa.email, code: code, password: "new-horse-battery", place: "app") }
    end

    assert_equal before, lisa.reload.encrypted_password
    assert_empty ActionMailer::Base.deliveries
  end

  test "a live-connection ticket and a Google Calendar note stop working once the account is switched off" do
    lisa = users(:lisa)
    ticket = Chat::Live.ticket_for(lisa)
    state = GoogleCalendar.state_for(lisa)
    assert_equal [ lisa, lisa ], [ Chat::Live.user_for(ticket), GoogleCalendar.user_for(state) ]

    switch_off(lisa)

    assert_nil Chat::Live.user_for(ticket)
    assert_nil GoogleCalendar.user_for(state)
  end

  test "a ticket or a note made before the account was switched off stays dead once it is switched on again" do
    lisa = users(:lisa)
    ticket = Chat::Live.ticket_for(lisa)
    state = GoogleCalendar.state_for(lisa)

    Admin::AccountSwitches.off(lisa, reason: "Asked to be shut out", by: users(:marcus), now: Time.current)
    Admin::AccountSwitches.on(lisa, by: users(:marcus), now: Time.current)

    assert_nil Chat::Live.user_for(ticket)
    assert_nil GoogleCalendar.user_for(state)
    assert_equal [ lisa, lisa ], [ Chat::Live.user_for(Chat::Live.ticket_for(lisa)), GoogleCalendar.user_for(GoogleCalendar.state_for(lisa)) ]
  end
end
