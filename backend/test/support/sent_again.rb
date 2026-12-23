# A press whose answer was lost, pressed again (Coach::SentAgain): the request just sent goes once more, as the app
# sends it. It must answer as it did the first time and write no row anywhere, so nothing is told, counted or charged
# twice. at: the time of the second press, for a test whose clock isn't standing still already. except: keys of the
# answer that can differ. Leaves the second answer as the response.
module SentAgain
  KEPT_ELSEWHERE = %w[schema_migrations ar_internal_metadata].freeze
  # A signed link made for each answer, good for a day from then.
  SIGNED = %w[calendar_file_url].freeze

  def assert_same_when_sent_again(at: nil, except: [])
    first, status, rows = response.parsed_body, response.status, every_row
    again = -> { send(request.request_method.downcase, request.fullpath, params: request.raw_post, headers: sent_headers) }
    at ? travel_to(at, &again) : again.call
    assert_equal status, response.status, response.body
    assert_equal first.except(*SIGNED, *except), response.parsed_body.except(*SIGNED, *except)
    assert_equal rows, every_row, "the second press wrote something"
  end

  private

  def sent_headers = { "Authorization" => request.headers["Authorization"], "Content-Type" => request.headers["Content-Type"].to_s }

  def every_row
    db = ActiveRecord::Base.connection
    db.uncached { (db.tables - KEPT_ELSEWHERE).index_with { |table| db.select_values("SELECT row_to_json(r)::text FROM #{table} r").sort } }
  end
end
