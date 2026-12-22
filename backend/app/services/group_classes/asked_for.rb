module GroupClasses
  # What a request for a group class says (spec, "A student starts a class"): to the coach on Requests,
  # and to the student on the request's own page. request: a Lesson or a RecurringSeries (AsksForClass).
  module AskedFor
    # "Group class of up to 4 students"
    def self.size(request) = "Group class of up to #{request.capacity} students"

    def self.price_line(request) = Price.line(Price.rows(request))

    # Label and value pairs for the student's page while the coach hasn't answered.
    def self.student_rows(request, coach_first_name)
      [ [ "Class", "Up to #{request.capacity} students. You get a link to send your friends once #{coach_first_name} accepts." ],
        [ "Price", [ price_line(request), distance_line(request, "#{coach_first_name}'s"), Price.least_line(request) ].compact.join(" ") ] ]
    end

    # For the coach, before they answer.
    def self.coach_lines(request)
      name = Copy.first_name(request.learner.name)
      [ "#{size(request)}. Once you accept, #{name} shares its link, and whoever opens it can join without asking you.",
        [ price_line(request), distance_line(request, "your"), Price.least_line(request) ].compact.join(" "), earn_line(request) ]
    end

    # "That includes your S$20 distance charge, split among the students.", or nil when there is none.
    def self.distance_line(request, whose)
      return unless request.surcharge_cents.positive?

      "That includes #{whose} #{Copy.money(request.surcharge_cents)} distance charge, split among the students."
    end

    # "You earn S$76.12 with 1 student, and S$184.80 with 4."
    def self.earn_line(request)
      alone, full = [ 1, request.capacity ].map { |students| students * request.fee.coach_receives_cents(Price.cents(request, students)) }
      "You earn #{Copy.money(alone)} with 1 student, and #{Copy.money(full)} with #{request.capacity}."
    end
    private_class_method :earn_line
  end
end
