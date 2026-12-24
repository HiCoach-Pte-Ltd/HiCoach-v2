require "test_helper"
require "minitest/mock"

# Google and Apple sign-in for accounts moved from v1 (spec, "Google and Apple for accounts moved
# from v1"). v1's ids are kept beside the login; v2 checks every sign-in itself, and a kept id only
# says which account a checked sign-in may belong to.
class Api::V1::MovedSignInsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  TOM = "tom@oldclub.example".freeze
  ENDED = "That sign-in has ended. Sign in with Google or Apple again.".freeze

  setup do
    ActionMailer::Base.deliveries.clear
    # Tom as the import wrote him: a password from v1, and the Google and Apple ids v1 held, kept aside.
    @tom = User.create!(email: TOM, name: "Tom Lee", password: "from-v1-password", v1_google_uid: "g-tom", v1_apple_uid: "a-tom")
  end

  def google(claims, params = {})
    Identity::GoogleToken.stub(:verify, { name: "Tom", hd: nil }.merge(claims)) do
      post "/api/v1/sessions/google", params: { id_token: "x" }.merge(params), as: :json
    end
  end

  def apple(claims)
    Identity::AppleToken.stub(:verify, claims) { post "/api/v1/sessions/apple", params: { identity_token: "x" }, as: :json }
  end

  def error_code = response.parsed_body.dig("error", "code")

  def assert_signed_in_as(user)
    assert_response :created
    assert response.parsed_body["token"].present?
    assert_equal user.id, response.parsed_body.dig("user", "id")
  end

  def password_opens?(email, password)
    post "/api/v1/sessions", params: { email: email, password: password }, as: :json
    response.status == 201
  end

  # A sign-in that is told a code is needed: what it answered with, to ask and to finish with.
  def confirmation
    assert_equal [ 409, "email_code_needed" ], [ response.status, error_code ]
    assert_nil response.parsed_body["token"]
    response.parsed_body.dig("error", "confirmation")
  end

  # Asks for the code and does the queued work.
  def ask(confirmation, from: nil)
    perform_enqueued_jobs do
      post "/api/v1/sign_in_codes", params: { confirmation: confirmation }, as: :json, env: { "REMOTE_ADDR" => from }.compact
    end
    response.status
  end

  def emailed_code(to: TOM)
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ to ], mail.to
    mail.text_part.body.to_s[/^\d{8}$/]
  end

  def wrong_code = emailed_code == "11111111" ? "22222222" : "11111111"

  def finish(confirmation, code, from: nil)
    post "/api/v1/sign_in_codes/finish", params: { confirmation: confirmation, code: code }, as: :json,
                                         env: { "REMOTE_ADDR" => from }.compact
  end

  # Tom's Google sign-in under another email, up to the emailed code.
  def tom_asks
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    confirmation.tap { |note| assert_equal 202, ask(note) }
  end

  def with_counting(&)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }, &)
  end

  # --- The id and the email both match -------------------------------------------------------------

  test "the kept Google id and the account's email together open the account with no password asked, where Google does not vouch for the inbox" do
    assert_no_difference("User.count") { google(uid: "g-tom", email: "Tom@OldClub.example") }
    assert_signed_in_as @tom
    assert_equal "g-tom", @tom.reload.google_uid
    assert_no_enqueued_jobs
    assert_no_emails

    # From then on the id opens the account on its own, also under another email.
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    assert_signed_in_as @tom
  end

  test "the password from v1 stays valid after Google is linked" do
    google(uid: "g-tom", email: TOM)
    assert_signed_in_as @tom
    assert password_opens?(TOM, "from-v1-password")
  end

  test "a moved account whose password was not carried opens the same way" do
    @tom.update_column(:encrypted_password, nil)
    google(uid: "g-tom", email: TOM)
    assert_signed_in_as @tom
    assert_equal "g-tom", @tom.reload.google_uid
  end

  test "without the kept id the same email still needs the account's password, as for everyone" do
    google(uid: "g-somebody-else", email: TOM)
    assert_equal [ 409, "password_needed" ], [ response.status, error_code ]
    assert_nil @tom.reload.google_uid
  end

  test "the kept Apple id and the account's email open the account, also when the email is an Apple private address" do
    @tom.update_column(:email, "x7k2m9@privaterelay.appleid.com")
    assert_no_difference("User.count") { apple(uid: "a-tom", email: "x7k2m9@privaterelay.appleid.com") }
    assert_signed_in_as @tom
    assert_equal "a-tom", @tom.reload.apple_uid
    assert_no_enqueued_jobs
  end

  test "an id from v1 is never proof: a sign-in that v2 can't verify opens nothing" do
    Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::InvalidToken }) do
      post "/api/v1/sessions/google", params: { id_token: "g-tom" }, as: :json
    end
    assert_equal [ 401, "invalid_token" ], [ response.status, error_code ]
    assert_nil @tom.reload.google_uid
  end

  test "a sign-in with no id in it is refused: it is nobody's, not the first account with no id" do
    assert_no_difference("User.count") { google(uid: nil, email: "nobody@newmail.example") }
    assert_equal [ 401, "invalid_token" ], [ response.status, error_code ]
    apple(uid: "", email: nil)
    assert_equal [ 401, "invalid_token" ], [ response.status, error_code ]
  end

  # --- The id matches, the email differs ----------------------------------------------------------

  test "the kept id under another email signs nobody in and makes no new account: a code is needed" do
    assert_no_difference("User.count") { google(uid: "g-tom", email: "tom.lee@newmail.example") }
    note = confirmation
    assert_equal "That account is linked to a HiCoach account under another email. Confirm with a code sent to that email.",
                 response.parsed_body.dig("error", "message")
    assert note.present?
    assert_nil @tom.reload.google_uid
    # Signing in sends nothing by itself.
    assert_no_enqueued_jobs
    assert_not User.exists?(email: "tom.lee@newmail.example")
  end

  test "asking emails the code to the account's address, and the answer shows that address masked" do
    travel_to t("2026-12-12 08:45")
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    note = confirmation
    assert_equal 202, ask(note)
    assert_equal({ "sent_to" => "t•••@o•••.example", "code_digits" => 8, "code_lasts_minutes" => 15 }, response.parsed_body)
    assert_emails 1

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ [ TOM ], "Your code to sign in to HiCoach with Google" ], [ mail.to, mail.subject ]
    [ mail.text_part, mail.html_part ].each do |part|
      text = part.body.to_s
      assert_includes text, "Hi Tom,"
      assert_includes text, "Here is your code to finish signing in to HiCoach with Google."
      assert_includes text, "that Google account opens your HiCoach account every time."
      assert_includes text, emailed_code
      assert_includes text, "It works once, until 9:00 am. If you asked more than once, only the code from the newest email works. HiCoach will never ask you for this code."
      assert_includes text, "If you didn't ask for this, ignore this email."
      refute_match(%r{https?://|href}, text)
    end
  end

  test "the right code links the id and signs the person in to the account, once and for good" do
    note = tom_asks
    assert_no_difference("User.count") { finish(note, emailed_code) }
    assert_signed_in_as @tom
    get "/api/v1/me", headers: bearer(response.parsed_body.fetch("token"))
    assert_response :ok
    assert_equal "g-tom", @tom.reload.google_uid

    # No code the next time, and the old password still works.
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    assert_signed_in_as @tom
    assert password_opens?(TOM, "from-v1-password")
  end

  test "neither answer holds the account's address or the code" do
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    answers = [ response.body ]
    ask(confirmation)
    answers << response.body
    code = emailed_code
    answers.each do |answer|
      refute_includes answer, TOM
      refute_includes answer, "oldclub"
      refute_includes answer, @tom.id
      refute_includes answer, code
    end
  end

  test "an Apple sign-in with no email in it finds the account by the kept id and needs the code too" do
    assert_no_difference("User.count") { apple(uid: "a-tom", email: nil) }
    note = confirmation
    ask(note)
    assert_equal "Your code to sign in to HiCoach with Apple", ActionMailer::Base.deliveries.last.subject
    finish(note, emailed_code)
    assert_signed_in_as @tom
    assert_equal [ "a-tom", nil ], @tom.reload.values_at(:apple_uid, :google_uid)
  end

  test "an account under an Apple private address is sent the code there, and the answer names no address" do
    @tom.update_column(:email, "x7k2m9@privaterelay.appleid.com")
    apple(uid: "a-tom", email: "another1@privaterelay.appleid.com")
    note = confirmation
    ask(note)
    assert_equal "your Apple private email address", response.parsed_body["sent_to"]
    finish(note, emailed_code(to: "x7k2m9@privaterelay.appleid.com"))
    assert_signed_in_as @tom
    assert_not User.exists?(email: "another1@privaterelay.appleid.com")
  end

  test "a wrong code is refused and nothing is linked" do
    note = tom_asks
    finish(note, wrong_code)
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]
    assert_equal "That code is not right or has run out. Type the one from the newest email, or ask for a new one.", response.parsed_body.dig("error", "message")
    assert_nil @tom.reload.google_uid

    finish(note, emailed_code)
    assert_signed_in_as @tom
  end

  test "a code stops working after 15 minutes" do
    note = tom_asks
    travel(15.minutes + 1.second) { finish(note, emailed_code) }
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]
    assert_nil @tom.reload.google_uid
  end

  test "five wrong tries burn the code: the right one is then refused" do
    note = tom_asks
    right = emailed_code
    5.times { finish(note, wrong_code) }
    finish(note, right)
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]
    assert_nil @tom.reload.google_uid
  end

  test "only the newest code works" do
    note = tom_asks
    older = emailed_code
    ask(note)
    newer = emailed_code
    skip "the two codes came out the same" if older == newer

    finish(note, older)
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]
    finish(note, newer)
    assert_signed_in_as @tom
  end

  # Nobody is signed in without a code redeemed in that very request.
  def assert_ended
    assert_equal [ 422, "sign_in_again" ], [ response.status, error_code ]
    assert_equal ENDED, response.parsed_body.dig("error", "message")
    assert_nil response.parsed_body["token"]
    assert_nil response.parsed_body["user"]
  end

  test "the right code sent a second time signs nobody in: the sign-in has ended, and the code is gone" do
    note = tom_asks
    code = emailed_code
    finish(note, code)
    assert_signed_in_as @tom
    assert_equal 0, EmailCode.count

    finish(note, code)
    assert_ended

    # Gone for anyone else: another sign-in for the same account can't use it.
    @tom.update_column(:google_uid, nil)
    finish(note, code)
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]
  end

  test "once the id is linked, a note left behind elsewhere opens nothing: not with no code, a wrong code or the code that worked" do
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    left_behind = confirmation # on another phone or browser
    note = tom_asks
    code = emailed_code
    finish(note, code)
    assert_signed_in_as @tom

    [ "", "99999999", code ].each do |tried|
      finish(left_behind, tried)
      assert_ended
    end
    assert_no_emails { ask(left_behind) }
    assert_ended
  end

  test "a note is worth nothing once the account no longer has that id kept for it, even with the right code" do
    note = tom_asks
    code = emailed_code
    @tom.update_columns(v1_google_uid: "g-someone-else")

    finish(note, code)
    assert_ended
    assert_nil @tom.reload.google_uid
    assert_no_emails { ask(note) }
    assert_ended
  end

  test "an account that links another Google id after the code was asked for keeps it, even with the right code" do
    note = tom_asks
    code = emailed_code
    @tom.update_columns(google_uid: "g-linked-in-v2")

    finish(note, code)
    assert_ended
    assert_equal "g-linked-in-v2", @tom.reload.google_uid
  end

  # What changes between reading the note and linking: the same checks are made again as the id is linked.
  test "a change in the moment between the note being read and the id being linked is refused the same way" do
    note = tom_asks
    code = emailed_code
    waiting = Identity::SignInCode.open(note)

    @tom.update_columns(google_uid: "g-linked-in-v2")
    refused = assert_raises(Identity::SignInCode::Refused) { Identity::SignInCode.finish(waiting, code: code) }
    assert_equal [ "sign_in_again", ENDED ], [ refused.code, refused.message ]
    assert_equal "g-linked-in-v2", @tom.reload.google_uid

    @tom.update_columns(google_uid: nil)
    users(:lisa).update_columns(google_uid: "g-tom")
    assert_raises(Identity::SignInCode::Refused) { Identity::SignInCode.finish(waiting, code: code) }
    assert_nil @tom.reload.google_uid

    users(:lisa).update_columns(google_uid: nil)
    @tom.update_columns(v1_google_uid: nil)
    assert_raises(Identity::SignInCode::Refused) { Identity::SignInCode.finish(waiting, code: code) }
    assert_nil @tom.reload.google_uid

    # Linked by this very sign-in a moment ago: the second of two requests at once.
    @tom.update_columns(v1_google_uid: "g-tom")
    assert_equal @tom, Identity::SignInCode.finish(waiting, code: code)
    [ "", code ].each do |tried|
      refused = assert_raises(Identity::SignInCode::Refused) { Identity::SignInCode.finish(waiting, code: tried) }
      assert_equal "sign_in_again", refused.code
    end
  end

  test "two accounts taking the same id in the same moment: the database lets one through, the other is refused cleanly" do
    note = tom_asks
    lisa = users(:lisa)
    # Lisa's request links the id after Tom's has looked and before it writes.
    just_then = ->(*) { lisa.update_columns(google_uid: "g-tom") || true }
    EmailCodes.stub(:redeem, just_then) { finish(note, "12345678") }
    assert_ended
    assert_nil @tom.reload.google_uid

    # The same at the sign-in itself: the look for the id finds nobody, and the id is then someone's.
    lisa.update_columns(google_uid: "g-tom")
    look = User.method(:find_by)
    missed = ->(*args, **named) { (args.first || named).key?(:google_uid) ? nil : look.call(*args, **named) }
    User.stub(:find_by, missed) { google(uid: "g-tom", email: TOM) }
    assert_equal [ 401, "invalid_token" ], [ response.status, error_code ]
    assert_nil @tom.reload.google_uid
  end

  test "the same sign-in sent twice asks nothing twice: each answer is the same, and nothing is emailed" do
    2.times do
      google(uid: "g-tom", email: "tom.lee@newmail.example")
      assert confirmation.present?
    end
    assert_no_enqueued_jobs
    assert_equal 1, User.where(v1_google_uid: "g-tom").count
  end

  test "a sign-in can be confirmed for 30 minutes; after that the person signs in again" do
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    note = confirmation
    travel(29.minutes) do
      assert_equal 202, ask(note)
      finish(note, wrong_code)
      assert_equal "invalid_code", error_code
    end
    travel(31.minutes) do
      assert_no_emails { ask(note) }
      assert_equal [ 422, "sign_in_again" ], [ response.status, error_code ]
      assert_equal ENDED, response.parsed_body.dig("error", "message")
      finish(note, "12345678")
      assert_equal [ 422, "sign_in_again" ], [ response.status, error_code ]
    end
  end

  test "a confirmation nobody was given, or none, or a list in its place, gets nothing" do
    [ "made-up", "", nil ].each do |note|
      assert_no_emails { ask(note) }
      assert_equal [ 422, "sign_in_again" ], [ response.status, error_code ]
      finish(note, "12345678")
      assert_equal [ 422, "sign_in_again" ], [ response.status, error_code ]
    end

    note = tom_asks
    [ { confirmation: [ note ] }, { code: [ emailed_code ] } ].each do |odd|
      post "/api/v1/sign_in_codes/finish", params: { confirmation: note, code: emailed_code }.merge(odd), as: :json
      assert_equal [ 400, "bad_request" ], [ response.status, error_code ]
    end
    assert_nil @tom.reload.google_uid
  end

  test "a code only links the id of the sign-in it was asked from" do
    daniel = users(:daniel)
    daniel.update_columns(v1_google_uid: "g-daniel")
    toms_google = tom_asks
    toms_code = emailed_code

    # Daniel's own sign-in, with Tom's code.
    google(uid: "g-daniel", email: "daniel@newmail.example")
    finish(confirmation, toms_code)
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]

    # Tom's Apple sign-in, with the code asked from his Google sign-in.
    apple(uid: "a-tom", email: nil)
    finish(confirmation, toms_code)
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]

    assert_equal [ nil, nil, nil ], [ daniel.reload.google_uid, @tom.reload.google_uid, @tom.apple_uid ]
    finish(toms_google, toms_code)
    assert_signed_in_as @tom
    assert_equal [ "g-tom", nil ], @tom.reload.values_at(:google_uid, :apple_uid)
  end

  test "a forgotten-password code is not a sign-in code, and the other way round" do
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: TOM }, as: :json }
    reset_code = emailed_code
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    note = confirmation
    finish(note, reset_code)
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]

    ask(note)
    post "/api/v1/password_resets/finish", params: { email: TOM, code: emailed_code, password: "new-horse-battery" }, as: :json
    assert_equal [ 422, "invalid_code" ], [ response.status, error_code ]
    assert password_opens?(TOM, "from-v1-password")
  end

  test "the test server's sample people are sent nothing" do
    @tom.update_column(:email, "tom@example.sg")
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    note = confirmation
    ENV["HICOACH_STAGING"] = "1"
    assert_no_emails { assert_equal 202, ask(note) }
  ensure
    ENV.delete("HICOACH_STAGING")
  end

  # --- Refused rather than guessed ------------------------------------------------------------------

  test "an id that another account has already linked opens that account, and the kept copy is left alone" do
    lisa = users(:lisa)
    lisa.update_columns(google_uid: "g-tom")
    google(uid: "g-tom", email: TOM)
    assert_signed_in_as lisa
    assert_equal [ nil, "g-tom" ], @tom.reload.values_at(:google_uid, :v1_google_uid)
    assert_no_enqueued_jobs
  end

  test "an id another account links after the code was asked for is not linked a second time, even with the right code" do
    note = tom_asks
    code = emailed_code
    users(:lisa).update_columns(google_uid: "g-tom")
    finish(note, code)
    # Its own sentence, which says nothing about the other account.
    assert_ended
    assert_nil @tom.reload.google_uid
    # And no more codes go out for a sign-in that can't be finished.
    assert_no_emails { ask(note) }
    assert_ended
  end

  test "an account that already has another Google id linked is not given a second one" do
    @tom.update_columns(google_uid: "g-linked-in-v2")
    assert_no_difference("User.count") { google(uid: "g-tom", email: "tom.lee@newmail.example") }
    assert_equal [ 409, "sign_in_another_way" ], [ response.status, error_code ]
    assert_equal "g-linked-in-v2", @tom.reload.google_uid
    assert_no_enqueued_jobs

    # With the account's own email too.
    google(uid: "g-tom", email: TOM)
    assert_equal [ 409, "sign_in_another_way" ], [ response.status, error_code ]
    assert_equal "g-linked-in-v2", @tom.reload.google_uid
  end

  test "an id kept for two accounts under another email is refused: no code, no new account" do
    chloe = User.create!(email: "chloe@oldclub.example", name: "Chloe Moh", v1_google_uid: "g-tom")
    assert_no_difference("User.count") { google(uid: "g-tom", email: "tom.lee@newmail.example") }
    assert_equal [ 409, "sign_in_another_way" ], [ response.status, error_code ]
    assert_equal "HiCoach can't match this sign-in to one account. Sign in with your email and password. \"Forgot password?\" sets a new one. " \
                 "New to HiCoach? Start with a different Google or Apple account.", response.parsed_body.dig("error", "message")
    assert_nil response.parsed_body.dig("error", "confirmation")
    assert_no_enqueued_jobs
    assert_equal [ nil, nil ], [ @tom.reload.google_uid, chloe.reload.google_uid ]
  end

  test "an id kept for two accounts opens the one whose email the sign-in has, and never the other" do
    chloe = User.create!(email: "chloe@oldclub.example", name: "Chloe Moh", v1_google_uid: "g-tom")
    google(uid: "g-tom", email: "chloe@oldclub.example")
    assert_signed_in_as chloe
    assert_equal [ "g-tom", nil ], [ chloe.reload.google_uid, @tom.reload.google_uid ]

    google(uid: "g-tom", email: TOM)
    assert_signed_in_as chloe
    assert_nil @tom.reload.google_uid
  end

  test "an email that is another account's goes by the rule for everyone: the kept id elsewhere changes nothing" do
    lisa = users(:lisa)
    # Google vouches for the inbox: a Workspace account.
    google(uid: "g-tom", email: lisa.email, hd: "example.sg")
    assert_signed_in_as lisa
    assert_equal [ "g-tom", nil ], [ lisa.reload.google_uid, @tom.reload.google_uid ]

    daniel = users(:daniel)
    apple(uid: "a-tom", email: daniel.email)
    assert_signed_in_as daniel
    assert_nil @tom.reload.apple_uid
  end

  test "a Google id is not looked for among Apple ids, or the other way round" do
    assert_difference("User.count", 1) { google({ uid: "a-tom", email: "new.person@newmail.example" }, adult: true) }
    assert_response :created
    assert_not_equal @tom.id, response.parsed_body.dig("user", "id")
    apple(uid: "g-tom", email: nil)
    assert_response :unauthorized
  end

  # --- Limits -----------------------------------------------------------------------------------------

  test "one account is sent five codes a day, and forgotten password has its own count" do
    with_counting do
      google(uid: "g-tom", email: "tom.lee@newmail.example")
      note = confirmation
      5.times { assert_equal 202, ask(note) }
      assert_equal [ 429, "too_many_tries" ], [ ask(note), error_code ]
      assert_equal "That is the most codes for one email in a day. The newest one works for 15 minutes. After that, try again tomorrow.", response.parsed_body.dig("error", "message")
      assert_emails 5

      perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: TOM }, as: :json }
      assert_response :accepted
      assert_emails 6
    end
  end

  test "one connection can ask 200 times an hour and try 400 times an hour" do
    with_counting do
      notes = 41.times.map do |i|
        User.create!(email: "moved#{i}@oldclub.example", name: "Moved #{i}", v1_google_uid: "g-#{i}")
        google(uid: "g-#{i}", email: "moved#{i}@newmail.example")
        confirmation
      end
      # Five each: the most for one account in a day.
      notes.first(40).each { |note| 5.times { assert_equal 202, ask(note) } }
      assert_equal 429, ask(notes.last)
      assert_equal "Too many tries from this connection. Try again in an hour.", response.parsed_body.dig("error", "message")
      assert_equal 202, ask(notes.last, from: "203.0.113.7")

      400.times { finish(notes.last, "00000000") }
      assert_equal "invalid_code", error_code
      finish(notes.last, "00000000")
      assert_response :too_many_requests
    end
  end

  test "a code whose job waited longer than a code lasts isn't sent" do
    tom_asks
    assert_emails 1
    job = SignInCodeJob.new(@tom.id, "google")
    job.enqueued_at = 16.minutes.ago
    job.perform_now
    assert_emails 1
    job.enqueued_at = 14.minutes.ago
    job.perform_now
    assert_emails 2
  end

  test "the code is in no log, even a log that keeps everything" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log, level: :debug)
    Rails.logger.broadcast_to(logger)
    note = tom_asks
    code = emailed_code
    finish(note, code)
    Rails.logger.stop_broadcasting_to(logger)

    assert_includes log.string, "Performed SignInCodeJob", "the log was being read"
    refute_match(/(?<![\w.:-])#{code}(?![\w-])/, log.string)
    # Nor the sign-in's note, which could ask for more codes for half an hour.
    assert_includes log.string, '"confirmation" => "[FILTERED]"'
    refute_includes log.string, note
  end
end
