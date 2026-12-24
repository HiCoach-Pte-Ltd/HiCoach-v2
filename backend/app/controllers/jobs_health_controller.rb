# What an uptime check asks every few minutes: 200 while the background jobs run, 503 when they don't. It is open to
# anyone, so it says nothing else.
class JobsHealthController < ActionController::Base
  def show
    ok = JobsHealth.ok?
    render plain: ok ? "Jobs are running." : "Jobs are not running.", status: ok ? :ok : :service_unavailable
  end
end
