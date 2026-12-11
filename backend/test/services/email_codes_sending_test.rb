require "test_helper"

# A try at a code while its email is leaving, and after the mail server refused it. The job that
# sends and the request that tries each have their own database connection, as they do for real, so
# these tests run outside a transaction and clear up after themselves.
class EmailCodesSendingTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  DANIEL = "daniel@example.sg".freeze # has a password, so a code is emailed
  NOBODY = "nobody@example.sg".freeze # no account, so nothing is emailed

  # Stands in for the mail server: holds each email until it is let go, or refuses it.
  class MailServer
    attr_accessor :refuses
    attr_reader :reached

    def initialize
      @reached = Queue.new
      @let_go = Queue.new
    end

    def delivering_email(_mail)
      raise IOError, "the mail server refused the email" if refuses

      @reached << true
      @let_go.pop
    end

    def let_go = @let_go << true
  end

  setup do
    @server = MailServer.new
    ActionMailer::Base.register_interceptor(@server)
  end

  teardown do
    ActionMailer::Base.unregister_interceptor(@server)
    ActionMailer::Base.deliveries.clear
    EmailCode.delete_all
  end

  def on_its_own_connection(&work) = Thread.new { Rails.application.executor.wrap(&work) }

  # A wrong code: whether it was taken, and how many wrong tries the address's code now has.
  def try(email)
    [ EmailCodes.redeem(email, "00000000", purpose: "password_reset"), EmailCode.where(email: email).pick(:wrong_tries) ]
  end

  test "a try doesn't wait for the email to leave, and sees what it sees for an address that is sent nothing" do
    # The first code for the address, then one that replaces it.
    2.times do
      sending = on_its_own_connection { Identity::PasswordReset.send_code(DANIEL) }
      assert @server.reached.pop(timeout: 5), "the email never reached the mail server"
      Identity::PasswordReset.send_code(NOBODY)

      tries = [ DANIEL, NOBODY ].map { |email| on_its_own_connection { try(email) } }
      assert tries.all? { _1.join(5) }, "a try waited for the mail server"
      assert_equal [ [ false, 1 ], [ false, 1 ] ], tries.map(&:value)
    ensure
      @server.let_go
      sending&.join
      tries&.each(&:join)
    end
  end

  test "after the mail server refuses the email, a try sees what it sees for an address that is sent nothing" do
    @server.refuses = true
    # With no code before, and with one.
    2.times do
      assert_raises(IOError) { Identity::PasswordReset.send_code(DANIEL) }
      Identity::PasswordReset.send_code(NOBODY)

      assert_equal [ [ false, 1 ], [ false, 1 ] ], [ try(DANIEL), try(NOBODY) ]
    end
  end
end
