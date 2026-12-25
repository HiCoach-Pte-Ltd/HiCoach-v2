require "test_helper"

# A parent takes over (Identity::ParentTakesOver) an account that staff join to another, or have joined (Admin::OldAccounts).
class Identity::ParentTakesJoinedAccountTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @sam = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: %w[admin])
    StaffMember.create!(email: @sam.email, user: @sam, approves_payouts: true)
    @lisa = users(:lisa)
    @lisa.update_columns(email: "lisa.old@example.sg", google_uid: "g-old", v1_google_uid: nil, apple_uid: nil)
    @new = User.create!(email: "lisa.new@example.sg", name: "Lisa", google_uid: "g-new", roles: %w[student])
  end

  def ready
    join = nil
    perform_enqueued_jobs { join = Admin::OldAccounts.start!(@lisa, email: @new.email, by: @sam, now: Time.current) }
    clear_enqueued_jobs
    assert Identity::OldAccountCode.finish(join, ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/])
    join
  end
  def move(join) = perform_enqueued_jobs { Admin::OldAccounts.move!(join.reload, by: @sam, now: Time.current) }

  def parent_takes(user, may)
    user.reload.update!(parent_needed: true)
    perform_enqueued_jobs { Identity::ParentTakesOver.ask(user, may) }
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]
    Identity::ParentTakesOver.call(user, email: may, code: code, name: "May Moh", adult: true, password: "tennis-on-sunday", place: "web")
  end

  test "once a parent took either account over, a code typed before moves nothing" do
    [ @lisa, @new ].each_with_index do |user, n|
      join = ready
      parent_takes(user, "may#{n}@example.sg")
      assert_raises(Admin::Refused) { Admin::OldAccounts.move!(join.reload, by: @sam, now: Time.current) }
      assert_equal "may#{n}@example.sg", user.reload.email
    end
  end

  test "after a join, the old sign-in reads which email opens the account only until a parent takes it over" do
    move(ready)
    said = -> { assert_raises(Identity::Access::Refused) { Identity::SocialLogin.google({ uid: "g-old", email: "lisa.old@example.sg", name: "Lisa", hd: "example.sg" }, adult: true) }.message }
    assert_includes said.call, "l...@example.sg"
    parent_takes(@lisa, "may@example.sg")
    assert_equal Identity::Access::CLOSED, said.call
  end

  test "after a join, a parent can take the account over with its first email, and nobody else's account with that one" do
    move(ready)
    assert_equal "email_taken", assert_raises(Requests::Refused) { parent_takes(users(:alex), "lisa.old@example.sg") }.code
    travel 2.minutes # Before that no second code goes to an address.
    parent_takes(@lisa, "lisa.old@example.sg")
    assert_equal [ "lisa.old@example.sg", true ], [ @lisa.reload.email, @lisa.valid_password?("tennis-on-sunday") ]
    assert_equal @lisa, Identity::Access.by_email("lisa.old@example.sg")
  end

  test "of a joined account only a parent's own code reaches the address, and none once it is switched off or was closed by itself" do
    old = -> { User.find_by!(email: "lisa.old@example.sg") }
    parents = EmailCodes::PURPOSES["parent_email"][:subject]
    sent = lambda do |purpose|
      EmailCodes.send_to("lisa.old@example.sg", purpose: purpose, name: "Lisa", new_email: "x@example.sg")
      ActionMailer::Base.deliveries.shift(100).map(&:subject)
    end
    move(ready)
    assert_equal @new, old.call
    ActionMailer::Base.deliveries.clear
    assert_equal [ [ "parent_email", [ parents ] ] ], EmailCodes::PURPOSES.keys.map { [ _1, sent.call(_1) ] }.reject { _2.empty? }
    Identity::Access.shut!(old.call, :switched_off_at, now: Time.current)
    assert_empty sent.call("parent_email")
    old.call.update_columns(switched_off_at: nil)
    assert_equal [ parents ], sent.call("parent_email")
    AccountJoin.delete_all
    assert_empty sent.call("parent_email"), "an account its own person closed"
  end
end
