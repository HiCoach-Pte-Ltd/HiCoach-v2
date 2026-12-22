require "test_helper"

# Cloud Run sends what the server sends, so the server compresses (config/application.rb).
class CompressedAnswersTest < ActionDispatch::IntegrationTest
  test "a page, its styles and the API's answers are compressed for a browser that takes it" do
    get "/daniel-reyes"
    page = response.body
    assert_nil response.headers["content-encoding"]

    styles = css_select("link[rel=stylesheet]").map { _1["href"] }.find { _1.include?("/web") }
    [ "/daniel-reyes", styles, "/api/v1/me" ].each do |path|
      get path, headers: { "Accept-Encoding" => "gzip" }
      assert_equal "gzip", response.headers["content-encoding"], path
      assert_includes response.headers["vary"], "Accept-Encoding"
    end

    get "/daniel-reyes", headers: { "Accept-Encoding" => "gzip" }
    assert_operator response.body.bytesize, :<, page.bytesize / 2
    assert_includes ActiveSupport::Gzip.decompress(response.body), "Daniel"
  end
end
