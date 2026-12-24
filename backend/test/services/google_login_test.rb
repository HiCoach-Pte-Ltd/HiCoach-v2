require "test_helper"

# Google's login server, played by a small server on this machine.
class GoogleLoginTest < ActiveSupport::TestCase
  ANSWER = '{"access_token":"t0k","expires_in":3600,"token_type":"Bearer"}'.freeze
  # What makes Google's library recognise a Cloud Run service. The jobs worker has none of them.
  SERVICE = %w[K_SERVICE K_REVISION K_CONFIGURATION].freeze

  setup do
    @was = ENV.to_h.slice("GCE_METADATA_HOST", "HOME", "http_proxy", "HTTP_PROXY", "GOOGLE_APPLICATION_CREDENTIALS", *SERVICE)
    @was.each_key { ENV.delete(_1) }
    ENV["HOME"] = Dir.mktmpdir # so that a developer's own Google login isn't found
    @port = TCPServer.open("127.0.0.1", 0) { _1.addr[1] }
    ENV["GCE_METADATA_HOST"] = "127.0.0.1:#{@port}"
    start_afresh
  end

  teardown do
    @server&.close
    FileUtils.remove_entry(ENV["HOME"])
    ENV.delete("GCE_METADATA_HOST")
    ENV.update(@was)
    Google::Cloud.env.compute_smbios.override_product_name = nil
    start_afresh
  end

  test "it signs in on a server Google's library doesn't recognise, such as the jobs worker" do
    google_answers
    assert_equal "Bearer t0k", authorization
  end

  test "after a silence it asks again, also when the server has run for long" do
    travel_the_librarys_clock(1.hour)
    assert_raises(Google::Auth::InitializationError) { authorization }

    google_answers
    assert_equal "Bearer t0k", authorization
  end

  private

  def authorization = GoogleLogin.credentials("https://www.googleapis.com/auth/cloud-platform").apply({})[:authorization]

  def start_afresh = Google::Cloud.env.compute_metadata.reset!

  # The library counts from when it was loaded, on a clock tests can't move.
  def travel_the_librarys_clock(ago)
    metadata = Google::Cloud.env.compute_metadata
    metadata.instance_variable_set(:@startup_time, Process.clock_gettime(Process::CLOCK_MONOTONIC) - ago)
  end

  def google_answers
    @server = TCPServer.new("127.0.0.1", @port)
    Thread.new do
      loop do
        asked = @server.accept
        nil while (line = asked.gets) && line != "\r\n"
        asked.write "HTTP/1.1 200 OK\r\nMetadata-Flavor: Google\r\nContent-Type: application/json\r\n" \
                    "Content-Length: #{ANSWER.bytesize}\r\nConnection: close\r\n\r\n#{ANSWER}"
        asked.close
      end
    rescue IOError
      nil # the test is over
    end
  end
end
