require "test_helper"
require "benchmark"

# What counts as a link in a chat message (spec, "Chat, 8 Dec 2026"): what is shown is what opens.
class Chat::LinksTest < ActiveSupport::TestCase
  def links(text)
    parts = Chat::Links.parts(text)
    assert_equal text, parts.map(&:first).join, "no word of the message is lost"
    parts.select(&:last).map(&:first)
  end

  test "http and https addresses, without the sentence's own full stop or bracket" do
    { "See https://example.com/court?id=2&x=%20a." => [ "https://example.com/court?id=2&x=%20a" ],
      "https://a.sg, http://b.example.com:8080/x\nand HTTPS://C.com!" => [ "https://a.sg", "http://b.example.com:8080/x", "HTTPS://C.com" ],
      "(https://en.example.org/Tennis_(sport)) or (https://example.com/a)." => [ "https://en.example.org/Tennis_(sport)", "https://example.com/a" ],
      "https://example.com/Court-A?Day=Sat" => [ "https://example.com/Court-A?Day=Sat" ],
      "看https://example.com/a。好" => [ "https://example.com/a" ],
      "Map: https://example.com: 5 min" => [ "https://example.com" ] }.each { |text, found| assert_equal found, links(text), text }
  end

  test "nothing else is a link: other kinds of address, half an address, and one that hides where it goes" do
    [ "See you at 11.", "example.com", "www.example.com", "javascript:alert(1)", "tel:+6591234567", "mailto:a@example.com", "ftp://example.com",
      "hicoach://home", "https://", "https://localhost/x", "https://127.0.0.1/x", "https://hicoach.app@other.example/", "https://hicoach.app:pay@other.example/",
      "https://aa.hicoach.app@other.example", "https://hicоach.app/pay", "https://hicoach.app\\@other.example", "xhttps://example.com" ].each { |text| assert_empty links(text), text }
  end

  test "a very long message is cut quickly" do
    assert_operator Benchmark.realtime { links("https://#{'a-' * 990}") }, :<, 1
    assert_operator Benchmark.realtime { links("https://a.sg/" + "),." * 660) }, :<, 1
  end

  test "HiCoach's own pages are told from sites that only look like them" do
    assert Chat::Links.own?("https://hicoach.app/daniel-reyes")
    [ "http://hicoach.app/x", "https://hicoach.app.other.example/", "https://hicoach.app:8443/", "https://other.example/hicoach.app" ].each { assert_not Chat::Links.own?(_1), _1 }
  end
end
