module Coach
  # The students a coach invites to their booking page by WhatsApp (design Invite-students and
  # Invite-share; spec, 7 Dec 2026). Each gets the coach's message with their own first name; "Send on
  # WhatsApp" opens wa.me with it ready, and the app marks the student sent. Kept 90 days.
  class InviteList
    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    def call
      students = @coach.invited_students.current(@now).order(:created_at, :id).to_a
      { booking_page: BookingPage.new(@coach).call, students: students.map { entry(_1) },
        sent_count: students.count(&:sent_at) }
    end

    def add!(name:, mobile:)
      student = @coach.invited_students.new(name: name.to_s.squish, mobile: mobile)
      refuse("invite_name") if student.name.blank? || student.name.length > 80
      refuse("invite_mobile") unless student.valid?
      student.save!
      entry(student)
    end

    def sent!(id)
      student = find!(id)
      student.update!(sent_at: @now) unless student.sent_at
      entry(student)
    end

    def remove!(id)
      find!(id).destroy!
    end

    private

    def entry(student)
      page = WebAddress.shown(@coach.booking_page_url)
      message = "Hi #{Copy.first_name(student.name)}, I've moved my bookings to HiCoach. Book your next lesson with me here: #{page}"
      { id: student.id, name: student.name, mobile: student.mobile, sent: student.sent_at.present?,
        message: message, whatsapp_url: "https://wa.me/#{student.mobile.delete('+')}?text=#{ERB::Util.url_encode(message)}" }
    end

    def find!(id)
      @coach.invited_students.current(@now).find_by(id: id) || refuse("invite_not_found")
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
