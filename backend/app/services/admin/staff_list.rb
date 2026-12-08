module Admin
  # Adding and removing people on the staff list (spec, "Admin panel sign-in", Decided 8 Dec 2026).
  # by: the staff member doing it. Raises Refused with the words to show.
  class StaffList
    class Refused < StandardError; end

    def initialize(by:, now: Time.current)
      @by = by
      @now = now
    end

    def add!(email)
      staff = StaffMember.new(email: email, added_by: @by)
      raise Refused, "#{staff.email} is already on the staff list." if StaffMember.active.exists?(email: staff.email)
      raise Refused, "Add a @#{StaffMember.domain} email." unless staff.save

      staff
    end

    # Nobody removes themselves, so the list is never left empty. The admin role goes with the place
    # on the list; the next click of someone removed finds them signed out.
    def remove!(staff)
      raise Refused, "You can't remove yourself." if staff.user_id == @by.id
      return staff if staff.removed?

      StaffMember.transaction do
        staff.update!(removed_at: @now, removed_by: @by)
        user = staff.user
        user&.update!(roles: user.roles - %w[admin]) unless StaffMember.active_user?(user)
      end
      staff
    end
  end
end
