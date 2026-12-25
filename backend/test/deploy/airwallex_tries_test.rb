require "test_helper"
require "open3"
require "tmpdir"

# deploy/staging/airwallex-tries.sh, which Joshua runs in Google's Cloud Shell, against a small stand-in for Airwallex's
# test site that keeps what it was sent. It says what Airwallex's pages say: the script is there to find out where they are wrong.
class AirwallexTriesScriptTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("../deploy/staging/airwallex-tries.sh")
  GCLOUD = "#!/usr/bin/env bash\necho \"the-$5\" | sed 's/--secret=//'\necho \"$*\" >> \"$FAKE/keys\"\n".freeze
  CURL = <<~'RUBY'.freeze
    #!/usr/bin/env ruby
    require "json"
    url = ARGV.find { _1.start_with?("https://") }
    abort "could go on to another address" if ARGV.include?("-H") && !(ARGV.each_cons(2).include?([ "--max-redirs", "0" ]) && ARGV.each_cons(2).include?([ "--proto", "=https" ]) && (ARGV & %w[-L --location]).empty?)
    said = STDIN.tty? || url.end_with?(".sh") ? "" : STDIN.read
    File.write("#{ENV['FAKE']}/calls", "#{ARGV.join(' ')}\n", mode: "a")
    (puts "echo 'All 6 are right. Nothing more to do.'"; exit) if url.end_with?("airwallex-checks.sh")
    abort "not the test site: #{url}" unless url.start_with?("https://api.sandbox.airwallex.com/api/v1/")
    way = url.delete_prefix("https://api.sandbox.airwallex.com/api/v1/").split("?").first
    sent = ARGV.include?("--data") ? JSON.parse(ARGV[ARGV.index("--data") + 1]) : {}
    kept = "#{ENV['FAKE']}/state"
    all = File.exist?(kept) ? JSON.parse(File.read(kept)) : { "pay" => {}, "refund" => {}, "dispute" => {}, "transfer" => { "tfr_1" => { "id" => "tfr_1", "reference" => "HiCoach check", "request_id" => "r", "status" => "SENT", "created_at" => "1" } } }
    odd = ENV["ODD"].to_s
    now = (all.values.sum(&:size) + 1).to_s.rjust(4, "0")
    no = { "code" => "invalid_status_for_operation" }
    pay = all["pay"]
    answer =
      case way
      when "authentication/login" then (puts '{"code":"credentials_invalid"}'; exit) if ENV["ODD"] == "a live key"; abort "no keys" unless said.include?("x-api-key: the-staging-airwallex-api-key"); { "token" => "the-token" }
      when "pa/payment_consents" then { "items" => [ { "id" => "cst_1", "customer_id" => "cus_1", "created_at" => "1", "payment_method" => { "type" => "card" } } ] }
      when "pa/payment_intents/create" then pay["int_#{now}"] = { "id" => "int_#{now}", "status" => "NEW", "amount" => sent["amount"], "merchant_order_id" => sent["merchant_order_id"], "created_at" => now }
      when "pa/payment_intents" then { "has_more" => false, "items" => pay.values.select { !url.include?("REQUIRES_CAPTURE") || _1["status"] == "REQUIRES_CAPTURE" } }
      when %r{\Apa/payment_intents/(\w+)/confirm} then it = pay[$1]; it["amount"] > 80 ? { "code" => "issuer_declined" } : it.merge!("status" => "REQUIRES_CAPTURE")
      when %r{\Apa/payment_intents/(\w+)/capture}
        it = pay[$1]
        it["status"] == "SUCCEEDED" ? no : it.merge!("status" => "SUCCEEDED", "captured_amount" => odd == "takes all" ? it["amount"] : sent["amount"])
      when %r{\Apa/payment_intents/(\w+)/cancel}
        it = pay[$1]
        next_one = it["status"] == "CANCELLED" ? no : it.merge!("status" => "CANCELLED")
        pay["int_again"] = { "id" => "int_again", "status" => "REQUIRES_CAPTURE", "merchant_order_id" => "a-lesson", "created_at" => "9" } if odd != "no new hold"
        next_one
      when %r{\Apa/payment_intents/(\w+)\z} then pay[$1]
      when "pa/refunds/create"
        open = all["dispute"].values.any? { _1["payment_intent_id"] == sent["payment_intent_id"] && _1["status"] == "REQUIRES_RESPONSE" }
        open && odd != "refunds while open" ? { "code" => "refund_not_allowed" } : all["refund"]["rfd_#{now}"] = sent.merge("id" => "rfd_#{now}", "status" => "ACCEPTED", "created_at" => now)
      when "pa/refunds"
        about = url[/payment_intent_id=(\w+)/, 1]
        asked = all["dispute"].values.find { _1["payment_intent_id"] == about && _1["stage"] == "RFI" }
        if asked
          asked["looked"] = asked["looked"].to_i + 1
          all["refund"]["rfd_hand"] = { "id" => "rfd_hand", "status" => "ACCEPTED", "amount" => 10, "payment_intent_id" => about, "created_at" => now } if asked["looked"] == 2 || odd == "refunds by itself"
        end
        { "items" => all["refund"].values.select { _1["payment_intent_id"] == about } }
      when %r{simulation/pa/payment_disputes/create} then all["dispute"]["dst_#{now}"] = { "id" => "dst_#{now}", "payment_intent_id" => sent["payment_intent_id"], "stage" => sent["stage"], "status" => "REQUIRES_RESPONSE", "amount" => 10, "created_at" => (now unless odd == "no time") }
      when %r{payment_disputes/(\w+)/escalate} then all["dispute"][$1].merge!("stage" => "CHARGEBACK")
      when %r{payment_disputes/(\w+)/resolve} then all["dispute"][$1].merge!("status" => sent["in_favor_of"] == "MERCHANT" ? "WON" : "LOST")
      when "pa/payment_disputes" then { "items" => all["dispute"].values }
      when %r{\Apa/payment_disputes/(\w+)\z} then all["dispute"][$1].merge!("status" => "ACCEPTED")
      when "transfers" then { "items" => all["transfer"].values }
      when %r{simulation/transfers/(\w+)/transition} then all["transfer"][$1].merge!("status" => sent["next_status"], "failure_reason" => sent["failure_type"])
      when %r{\Atransfers/(\w+)\z} then all["transfer"][$1]
      when "financial_transactions" then { "has_more" => false, "items" => [ { "source_type" => "PAYMENT_ATTEMPT", "source_id" => "att_1" } ] }
      else abort "unknown: #{way}"
      end
    File.write(kept, all.to_json)
    puts answer.to_json
  RUBY

  def run_it(*numbers, odd: "", held: nil)
    Dir.mktmpdir do |fake|
      { "gcloud" => GCLOUD, "curl" => CURL }.each do |name, text|
        File.write(File.join(fake, name), text)
        File.chmod(0o755, File.join(fake, name))
      end
      File.write(File.join(fake, "state"), { pay: { held => { id: held, status: "REQUIRES_CAPTURE", merchant_order_id: "a-lesson", created_at: "1" } }, refund: {}, dispute: {}, transfer: {} }.to_json) if held
      said, status = Bundler.with_unbundled_env do
        Open3.capture2e({ "PATH" => "#{fake}:#{ENV['PATH']}", "FAKE" => fake, "PAUSE" => "0", "ODD" => odd }, "bash", SCRIPT.to_s, *numbers.map(&:to_s), stdin_data: "\n" * 4)
      end
      return [ said, status.success?, File.read(File.join(fake, "calls")), File.read(File.join(fake, "keys")) ]
    end
  end

  test "as Airwallex's pages say it is: all come out right in one go, only the test site is asked, and no key is shown" do
    said, well, calls, keys = run_it
    assert well, said
    assert_equal %w[1 2 4 5 7 3], said.scan(/^Number (\d) is right\.$/).flatten
    assert_includes said, "ALL RIGHT: 1 2 4 5 7 3."
    assert_no_match(/the-staging|the-token|x-api-key/, said + calls)
    assert_equal %w[api.sandbox.airwallex.com raw.githubusercontent.com], calls.scan(%r{https://([^/ ]+)}).flatten.uniq.sort
    assert_equal %w[staging-airwallex-api-key staging-airwallex-client-id], keys.scan(/--secret=(\S+)/).flatten.uniq.sort
  end

  test "the rest, after an hour: the list of what moved, a bank's no and a hold that is let go" do
    said, well, = run_it(8, 6, 9, held: "int_lesson")
    assert well, said
    assert_includes said, "ALL RIGHT: 8 6 9."
  end

  test "with keys the test site doesn't take, such as the real account's, nothing is tried" do
    said, well, calls, = run_it(odd: "a live key")
    assert_not well
    assert_match(/STOPPED at number 0: Airwallex's test site doesn't take the saved test keys/, said)
    assert_equal 1, calls.lines.size
    assert_no_match(/the-staging/, said + calls)
  end

  { "takes all" => [ 5, "wasn't taken" ], "refunds while open" => [ 4, "made a refund while the bank's dispute was open" ], "no time" => [ 4, "something HiCoach needs is missing" ],
    "refunds by itself" => [ 3, "refunded the student BY ITSELF" ], "no new hold" => [ 9, "no new hold" ] }.each do |odd, (number, words)|
    test "it stops at the first surprise: #{odd}" do
      said, well, = run_it(number, 7, odd: odd, held: ("int_lesson" if number == 9))
      assert_not well
      assert_match(/STOPPED at number #{number}: .*#{Regexp.escape(words)}/, said)
      assert_not_includes said, "=== Number 7"
      assert_includes said, "Send Claude everything above."
    end
  end
end
