# Sends the browser on by path alone ("/admin/chats"). The rehearsal site is opened through Google Cloud Shell, where
# the address in the browser isn't the site's own, which Google answers with "Forbidden" (docs/deploy/rehearsal.md).
class RelativeRedirects
  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    own = ActionDispatch::Request.new(env).host_with_port
    headers["location"] = headers["location"].sub(%r{\Ahttps?://#{Regexp.escape(own)}(?=/(?![/\\\t]))}, "") if headers["location"]
    [ status, headers, body ]
  end
end
