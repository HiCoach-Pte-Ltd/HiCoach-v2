# What a page may do, told to the browser on every page: no old plug-ins, no other address for the page's own links, and
# no other site may show the page inside its own. Which scripts may run is only reported so far (lib/middleware/script_policy.rb).
Rails.application.config.content_security_policy do |policy|
  policy.object_src :none
  policy.base_uri :self
  policy.frame_ancestors :self
end

# The word each of a page's own scripts carries: <script nonce="<%= content_security_policy_nonce %>">.
Rails.application.config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
Rails.application.config.content_security_policy_nonce_directives = %w[script-src]
