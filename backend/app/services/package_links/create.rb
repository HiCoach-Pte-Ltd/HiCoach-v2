module PackageLinks
  # The coach sends one of their packages as a link (spec, "Payment links"): to one of their
  # students, whose paying login alone can then buy through it, or to a new student, where whoever
  # signs in and buys first has it. The package must be on offer.
  class Create
    def initialize(coach_profile, params)
      @coach = coach_profile
      @params = params
    end

    # The PackageLink. Raises Requests::Refused (not_found, package_paused, link_student, person_switched_off).
    def call
      package = @coach.packages.kept.find_by(id: @params[:package_id].to_s) ||
                raise(Requests::Refused.new("not_found", "That isn't one of your packages."))
      refuse("package_paused") unless package.active?
      raise Requests::Refused.new("package_price", Copy.package_under_fee(Package.min_price_cents(package.hours))) if package.under_its_fee?

      pair = student
      PackageLink.create!(coach_profile: @coach, package: package, payer: pair&.payer, learner: pair&.learner)
    end

    private

    # The student picked, as one of the coach's students (who learns and who pays); nil for a new student.
    def student
      given = @params[:student] || {}
      return nil if ActiveModel::Type::Boolean.new.cast(given[:new])

      pair = @coach.coach_students.includes(:payer, :learner).find_by(learner_id: given[:learner_id].to_s, payer_id: given[:payer_id].to_s) ||
             refuse("link_student")
      pair.tap { Identity::Access.check_student!(_1) }
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
