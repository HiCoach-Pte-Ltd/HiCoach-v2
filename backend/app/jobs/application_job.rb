class ApplicationJob < ActiveJob::Base
  # The jobs share a few threads. One that waits for Firebase, Amazon or Google Calendar can hold a thread for up to a minute, so
  # while they answer slowly, the others (card charges, holds, codes) go first. The lower number goes first, and 0 is usual.
  AFTER_THE_OTHERS = 10

  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
end
