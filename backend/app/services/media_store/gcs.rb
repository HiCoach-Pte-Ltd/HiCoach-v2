module MediaStore
  # The Cloud Storage bucket, through its JSON API and V4 signed links
  # (https://cloud.google.com/storage/docs/access-control/signing-urls-manually). Links are signed by
  # the service account `signer` with the IAM Credentials API (signBlob), so no key file is kept: the
  # account needs Service Account Token Creator on itself, and Storage Object Admin on the bucket.
  class Gcs
    HOST = "storage.googleapis.com".freeze
    SCOPE = "https://www.googleapis.com/auth/cloud-platform".freeze

    def initialize(bucket:, signer:)
      @bucket = bucket
      @signer = signer
    end

    # A link for one PUT of the file, which must send `headers`: the content type, the size range
    # (Cloud Storage refuses a bigger file) and "only if nothing is there yet", so the link can't be
    # used a second time to swap the file once it is sent. Every key is made new for its link. The
    # bucket's CORS settings must list each header for a browser to send it (docs/deploy/staging.md,
    # step 5).
    def upload(key, content_type:, max_bytes:, expires_in:)
      headers = MediaStore.upload_headers(content_type, max_bytes)
      { url: signed_url("PUT", key, headers, expires_in), headers: headers }
    end

    # A file the backend holds, in one request (the JSON API's simple upload).
    def write(key, data, content_type:)
      uri = URI("https://#{HOST}/upload/storage/v1/b/#{escape(@bucket)}/o?uploadType=media&name=#{escape(key)}")
      check!(api(Net::HTTP::Post, uri, data, content_type: content_type))
    end

    def read_url(key, expires_in:)
      signed_url("GET", key, {}, expires_in)
    end

    def info(key)
      response = api(Net::HTTP::Get, object_uri(key))
      return if response.is_a?(Net::HTTPNotFound)

      check!(response)
      json = JSON.parse(response.body)
      { byte_size: json.fetch("size").to_i, content_type: json["contentType"] }
    end

    def start(key, length)
      response = api(Net::HTTP::Get, URI("#{object_uri(key)}?alt=media"), headers: { "Range" => "bytes=0-#{length - 1}" })
      return if response.is_a?(Net::HTTPNotFound)

      check!(response)
      response.body.to_s.b.byteslice(0, length)
    end

    def delete(key)
      response = api(Net::HTTP::Delete, object_uri(key))
      check!(response) unless response.is_a?(Net::HTTPNotFound)
    end

    private

    def signed_url(method, key, headers, expires_in)
      now = Time.now.utc
      stamp = now.strftime("%Y%m%dT%H%M%SZ")
      scope = "#{now.strftime('%Y%m%d')}/auto/storage/goog4_request"
      signed = headers.merge("host" => HOST).transform_keys(&:downcase).sort.to_h
      signed_names = signed.keys.join(";")
      query = { "X-Goog-Algorithm" => "GOOG4-RSA-SHA256", "X-Goog-Credential" => "#{@signer}/#{scope}",
                "X-Goog-Date" => stamp, "X-Goog-Expires" => expires_in.to_i.to_s, "X-Goog-SignedHeaders" => signed_names }
      canonical_query = query.sort.map { |k, v| "#{escape(k)}=#{escape(v)}" }.join("&")
      path = "/#{@bucket}/#{key.split('/').map { escape(_1) }.join('/')}"
      canonical = [ method, path, canonical_query, signed.map { |k, v| "#{k}:#{v.to_s.strip}\n" }.join, signed_names,
                    "UNSIGNED-PAYLOAD" ].join("\n")
      to_sign = [ "GOOG4-RSA-SHA256", stamp, scope, Digest::SHA256.hexdigest(canonical) ].join("\n")
      "https://#{HOST}#{path}?#{canonical_query}&X-Goog-Signature=#{sign(to_sign).unpack1('H*')}"
    end

    # RFC 3986: everything but letters, digits and - . _ ~ is escaped.
    def escape(text) = ERB::Util.url_encode(text)

    def sign(text)
      uri = URI("https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/#{@signer}:signBlob")
      response = api(Net::HTTP::Post, uri, { payload: Base64.strict_encode64(text) }.to_json, read_timeout: 5)
      check!(response)
      Base64.decode64(JSON.parse(response.body).fetch("signedBlob"))
    end

    def object_uri(key)
      URI("https://#{HOST}/storage/v1/b/#{escape(@bucket)}/o/#{escape(key)}")
    end

    def api(request_class, uri, body = nil, content_type: "application/json", headers: {}, read_timeout: 15)
      request = request_class.new(uri)
      request["Authorization"] = authorization
      headers.each { |name, value| request[name] = value }
      if body
        request["Content-Type"] = content_type
        request.body = body
      end
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: read_timeout, max_retries: 0) { _1.request(request) }
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => e
      raise Unavailable, "#{e.class}: #{e.message}"
    end

    def check!(response)
      raise Unavailable, "#{response.code} #{response.body.to_s.first(200)}" unless response.is_a?(Net::HTTPSuccess)
    end

    # Whatever keeps Google from giving the login, only the photos and files are missing, not the page they are on.
    def authorization
      credentials.apply({})[:authorization]
    rescue StandardError => e
      raise Unavailable, "Couldn't sign in to Google (#{e.class})"
    end

    def credentials
      @credentials ||= GoogleLogin.credentials(SCOPE)
    end
  end
end
