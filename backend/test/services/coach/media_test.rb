require "test_helper"

module Coach
  # The links of a page with many photos (Find a coach): signed side by side, kept, and each on its own when one fails.
  class MediaTest < ActiveSupport::TestCase
    KEYS = (1..20).map { "coaches/#{_1}/photo/a.jpg" }.freeze

    setup { @cache, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new }
    teardown { Rails.cache = @cache }

    # A store whose answers wait until `together` of them are asked for at once; the keys in `broken` fail.
    def store(together: 1, broken: [])
      @asked = Queue.new
      gate = Queue.new
      Object.new.tap do |store|
        asked = @asked
        store.define_singleton_method(:read_url) do |key, **|
          asked << key
          together.times { gate << true } if asked.size == together
          raise MediaStore::Unavailable, "asked alone" unless gate.pop(timeout: 5)
          raise MediaStore::Unavailable, "down" if broken.include?(key)

          gate << true
          "https://photos.example/#{key}"
        end
      end
    end

    test "a page's links are asked for side by side, once each, and kept for the next page" do
      MediaStore.stub(:current, store(together: 20)) do
        Media.ready(KEYS + [ nil, KEYS.first ])
        Media.ready(KEYS)
        assert_equal(KEYS.map { "https://photos.example/#{_1}" }, KEYS.map { Media.link(_1) })
        assert_equal KEYS, Array.new(@asked.size) { @asked.pop }.sort_by { KEYS.index(_1) }
      end
    end

    test "one photo that fails leaves the others, and nothing more is asked for a minute" do
      MediaStore.stub(:current, store(together: 20, broken: [ KEYS[3] ])) do
        Media.ready(KEYS)
        assert_equal [ KEYS[3] ], KEYS.reject { Media.link(_1) }
        Media.ready([ "coaches/21/photo/a.jpg" ])
        assert_equal 20, @asked.size
      end
    end

    test "without a store there is nothing to do" do
      MediaStore.stub(:current, nil) { assert_nil Media.ready(KEYS) }
    end
  end
end
