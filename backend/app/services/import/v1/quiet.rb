module Import
  module V1
    # While the import runs, nothing may reach a person and no money or credit may move. With Quiet
    # on, each of these stops the run with Reached instead of happening:
    #   - queueing a job, which is also how mail is sent later (config/initializers/v1_import_quiet.rb)
    #   - sending an email now, a web request (Airwallex, Google, push, weather) and a live message to
    #     an open app (the same initializer)
    #   - saving, touching or destroying a record the normal way, which would run its callbacks:
    #     credit (Credits::Settle), notifications, calendars (ApplicationRecord). The import writes
    #     rows with insert_all, which runs none.
    # It is on for the whole process, not one thread: the import runs alone in its own process.
    module Quiet
      # Not a StandardError, so no "rescue => e" between the attempt and the run can swallow it.
      class Reached < Exception; end # rubocop:disable Lint/InheritException

      def self.on? = @on == true

      def self.during
        was, @on = @on, true
        yield
      ensure
        @on = was
      end

      def self.refuse!(what)
        raise Reached, "The v1 import tried to #{what}. It must never do that, so it stopped." if on?
      end
    end
  end
end
