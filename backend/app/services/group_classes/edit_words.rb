module GroupClasses
  # The coach changes what a class is called and what it covers, until it is over (spec, "Group classes"): this class,
  # or for a week of a weekly class still running, this and every later one ("all_later", as Cancel's), the weeks not
  # made yet included. Only the texts sent change, with Form's limits; an empty one clears it. Nobody is told, and
  # nothing else about the class changes.
  class EditWords
    LIMITS = { title: LessonLinks::Form::TITLE_MAX, description: Form::DESCRIPTION_MAX }.freeze

    # The scopes open now: none once the class is over or cancelled.
    def self.scopes(group_class, now:)
      return [] unless group_class.status == "open" && group_class.ends_at > now

      [ "this_class", ("all_later" if group_class.group_class_series&.status == "active") ].compact
    end

    def initialize(group_class, params, now:)
      @group_class = group_class
      @params = params
      @now = now
    end

    def call
      CoachLock.with(@group_class.coach_profile) do
        scopes = self.class.scopes(@group_class.reload, now: @now)
        refuse("class_over") if scopes.empty?
        scope = @params[:scope].presence || "this_class"
        refuse("class_scope") unless scopes.include?(scope)

        words = read_words
        Cancel.classes_for(@group_class, scope).each { _1.update!(words) }
        @group_class.group_class_series.update!(words) if scope == "all_later"
      end
      @group_class.reload
    end

    private

    def read_words
      LIMITS.each_with_object({}) do |(key, max), words|
        next unless @params.key?(key) && (@params[key].nil? || @params[key].is_a?(String))

        words[key] = @params[key]&.strip.presence
        refuse("class_text") if words[key] && words[key].length > max
        BlockedWords.check!(words[key], code: "class_text")
      end
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
