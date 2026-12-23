# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.
#
# Puma starts a configurable number of processes (workers) and each process
# serves each request in a thread from an internal thread pool.
#
# You can control the number of workers using ENV["WEB_CONCURRENCY"]. You
# should only set this value when you want to run 2 or more workers. The
# default is already 1. You can set it to `auto` to automatically start a worker
# for each available processor.
#
# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# As a rule of thumb, increasing the number of threads will increase how much
# traffic a given process can handle (throughput), but due to CRuby's
# Global VM Lock (GVL) it has diminishing returns and will degrade the
# response time (latency) of the application.
#
# 12 of them, not Rails' usual 3: a booking keeps its thread for about 2 seconds while Airwallex answers, and with
# 3 everybody else waited behind it. Measured on two servers of the live size (23 Dec 2026), while 100 people
# booked at once: with 3, somebody else's Home took 18 seconds; with 12, 4. The test site keeps 3: its jobs run
# beside the pages and share its few database connections.
#
# Any libraries that use a connection pool or another resource pool should
# be configured to provide at least as many connections as the number of
# threads. This includes Active Record's `pool` parameter in `database.yml`.
threads_count = ENV.fetch("RAILS_MAX_THREADS", ENV["SOLID_QUEUE_IN_PUMA"] ? 3 : 12)
threads threads_count, threads_count

# The most one request may hold: 2 MB. Anything bigger is refused (413) before the app reads it. HiCoach's own requests
# are words and times (the largest is an iPhone's calendar, PhoneCalendars); photos and videos go straight to Google's
# storage. Without it, six people sending 50 MB each, with no sign-in, took all of the server's 1 GB and it stopped for
# everybody (tried 24 Dec 2026). config/initializers/json_requests.rb keeps small ones from doing the same.
http_content_length_limit 2 * 1024 * 1024

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
port ENV.fetch("PORT", 3000)

# Allow puma to be restarted by `bin/rails restart` command.
plugin :tmp_restart

# Run the Solid Queue supervisor inside of Puma for single-server deployments.
if ENV["SOLID_QUEUE_IN_PUMA"]
  plugin :solid_queue
  # In this process, as threads. Left to itself it starts four more copies of the app (about 180 MB each), which took
  # the test site over its 1 GB: Cloud Run stopped it every 13 seconds and every page froze meanwhile (23 Dec 2026).
  solid_queue_mode :async
end

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]
