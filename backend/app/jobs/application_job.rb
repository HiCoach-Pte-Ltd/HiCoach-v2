class ApplicationJob < ActiveJob::Base
  # The jobs share a few threads. One that waits for Firebase, Amazon or Google Calendar can hold a thread for up to a minute, so
  # while they answer slowly, the others (card charges, holds, codes) go first. The lower number goes first, and 0 is usual.
  AFTER_THE_OTHERS = 10
  # When Firebase or Amazon takes the connection and then says nothing, each push, email or code waits for it, a minute at worst. So
  # only a few go at a time, and with 10 threads (config/queue.yml) 2 are left for charges, holds and the rest. Those that wait
  # for their turn don't count as jobs nobody runs (JobsHealth). duration outlasts the slowest one, and is how long a place
  # can stay taken after a worker was killed.
  PUSHES = { to: 3, key: "pushes", group: "pushes", duration: 10.minutes }.freeze
  CODES = { to: 2, key: "codes", group: "codes", duration: 10.minutes }.freeze
  EMAILS = { to: 3, key: "emails", group: "emails", duration: 10.minutes }.freeze

  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
end
