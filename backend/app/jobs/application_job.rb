class ApplicationJob < ActiveJob::Base
  # The jobs share a few threads. One that waits for Firebase, Amazon or Google Calendar can hold a thread for up to a minute, so
  # while they answer slowly, the others (card charges, holds, codes) go first. The lower number goes first, and 0 is usual.
  AFTER_THE_OTHERS = 10
  # When such a helper takes the connection and then says nothing, each job waits for it, a minute at worst. So only a few go
  # at a time, and at least 2 of the 10 threads (config/queue.yml) stay free for the jobs that move money, whatever is silent
  # (test/jobs/slow_helpers_test.rb does the sum, with CalendarBusyJob's one). Those that wait for their turn don't count as
  # jobs nobody runs (JobsHealth), and the lower priority number goes first: a code before the emails. duration outlasts the
  # slowest one, and is how long a place can stay taken after a worker was killed.
  PUSHES = { to: 3, key: "pushes", group: "helpers", duration: 10.minutes }.freeze
  MAIL = { to: 3, key: "mail", group: "helpers", duration: 10.minutes }.freeze
  # Google Calendar, the weather and Apple's sign-in link; the weather goes before the calendars.
  # shortcut: one place for all coaches' calendars. With 20 coaches a change is at Google in about a second (tried with answers
  # of 0.3 s); give it a second place, and the worker more threads, when several hundred have connected theirs.
  ONE_AT_A_TIME = { to: 1, key: "one at a time", group: "helpers", duration: 10.minutes }.freeze

  # A job that asks Airwallex about everything that is due, every 5 minutes. While Airwallex says nothing a run can take an
  # hour, and the runs that piled up took all the threads: no code, notice or reminder went out. A new run is dropped while one
  # is going. duration: one that takes longer keeps the others off for this long, and up to 10 minutes more, until the queue next
  # clears old locks: the next starts at most 30 minutes after it. One cut short by a release goes on with the new worker, and
  # one whose worker was killed makes room after about 5 minutes, when that worker is found gone.
  ONE_RUN = { to: 1, duration: 15.minutes, on_conflict: :discard }.freeze

  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
end
