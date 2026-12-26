module Admin
  # Stopping a student booking and lifting it, from their page (Admin::BookingStops).
  class BookingStopsController < BaseController
    # POST /students/:student_id/booking_stop {reason}
    def create
      act { BookingStops.stop(student, reason: text_param(:reason), by: current_staff, now: Time.current) && "#{student.name} can't book now." }
    end

    # DELETE /students/:student_id/booking_stop
    def destroy
      act { BookingStops.lift(student, by: current_staff, now: Time.current) && lifted }
    end

    private

    # Somebody whose account is off can't book yet either.
    def lifted
      return "#{student.name} can book again." unless Identity::Access.refused?(student)

      "The stop is lifted. #{student.name} still can't book: the account is #{Identity::Access.shut_how(student)}."
    end

    def student = @student ||= Students.all.find(params[:student_id])

    def act
      redirect_to admin_student_path(student, anchor: "booking"), notice: yield
    rescue Refused => e
      redirect_to admin_student_path(student, anchor: "booking"), **refusal(e)
    end
  end
end
