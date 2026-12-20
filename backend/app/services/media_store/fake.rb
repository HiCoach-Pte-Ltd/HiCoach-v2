module MediaStore
  # A store in memory, for development and tests. put stands for the app's upload.
  class Fake
    BASE = "https://storage.example.test".freeze

    attr_reader :deleted

    def initialize
      @objects = {}
      @deleted = []
    end

    def upload(key, content_type:, max_bytes:, expires_in:)
      { url: "#{BASE}/upload/#{key}?expires_in=#{expires_in.to_i}",
        headers: { "Content-Type" => content_type, "x-goog-content-length-range" => "0,#{max_bytes}" } }
    end

    def put(key, byte_size:, content_type:)
      @objects[key] = { byte_size: byte_size, content_type: content_type }
    end

    def write(key, data, content_type:)
      put(key, byte_size: data.bytesize, content_type: content_type)
    end

    def read_url(key, expires_in:)
      "#{BASE}/#{key}?expires_in=#{expires_in.to_i}"
    end

    def info(key)
      @objects[key]
    end

    def delete(key)
      @deleted << key
      @objects.delete(key)
    end
  end
end
