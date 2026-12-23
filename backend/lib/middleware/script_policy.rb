# Tells the browser which scripts a page may run, for now only to say in its console what it would have refused
# ("report only"): nothing is switched off. Allowed are the scripts the page itself marks with this answer's nonce, a word
# made new each time, and what those load in turn ('strict-dynamic'): Airwallex's card form, Google's and Apple's sign-in
# and whatever they bring along. "https:" is for browsers that don't know 'strict-dynamic' (iOS 15.3 and older).
#
# Rails sends one policy, and that one is in force (config/initializers/content_security_policy.rb), so this one is added here.
#
# shortcut: report only. When to change it: once the card form, Google Pay, Apple Pay and both sign-ins were used on the
# test site with nothing about "script-src" in the console. Then the line goes into the initializer and this file goes.
class ScriptPolicy
  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    nonce = env[ActionDispatch::ContentSecurityPolicy::Request::NONCE]
    if nonce && headers["content-type"].to_s.start_with?("text/html")
      headers["content-security-policy-report-only"] = "script-src 'nonce-#{nonce}' 'strict-dynamic' https:"
    end
    [ status, headers, body ]
  end
end
