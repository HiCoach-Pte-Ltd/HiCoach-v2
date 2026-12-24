module Admin
  # Adding and removing people on the staff list (spec, "Admin panel sign-in", Decided 8 Dec 2026).
  # by: the staff member doing it. Raises Refused with the words to show.
  class StaffList
    class Refused < Admin::Refused; end

    def initialize(by:, now: Time.current)
      @by = by
      @now = now
    end

    def add!(email)
      staff = StaffMember.new(email: email, added_by: @by)
      already = "#{staff.email} is already on the staff list."
      raise Refused.new(already, field: :email) if StaffMember.active.exists?(email: staff.email)
      raise Refused.new("Add a @#{StaffMember.domain} email.", field: :email) unless staff.save

      staff
    rescue ActiveRecord::RecordNotUnique
      # Added twice at the same moment, by a second press or by someone else.
      raise Refused.new(already, field: :email)
    end

    # Who approves payouts (Decided, Joshua, 9 Dec 2026): only someone who does can name another or
    # take it away, and nobody takes it from themselves, so there is always someone who can.
    def approves_payouts!(staff, approves)
      one_at_a_time(staff) do
        raise Refused, "Only someone who approves payouts can change who does." unless StaffMember.approves_payouts?(@by)
        raise Refused, "You can't take this from yourself." if !approves && staff.user_id == @by.id
        raise Refused, "#{staff.email} is no longer on the staff list." if staff.removed?

        next if staff.approves_payouts? == approves

        staff.update!(approves_payouts: approves)
        StaffAction.create!(staff: @by, words: approves ? "Let #{staff.email} approve payouts" : "Took approving payouts away from #{staff.email}")
      end
      staff
    end

    # Nobody removes themselves, so the list is never left empty. The admin role goes with the place
    # on the list; the next click of someone removed finds them signed out. A browser they were signed in to stays
    # signed out when they are added again (Identity::Access.stamp): it may be on a lost computer. Someone who approves
    # payouts is removed only by another who does, so the approvers can't be removed by the rest.
    def remove!(staff)
      one_at_a_time(staff) do
        raise Refused, "You can't remove yourself." if staff.user_id == @by.id
        next if staff.removed?
        if staff.approves_payouts? && !StaffMember.approves_payouts?(@by)
          raise Refused, "#{staff.email} approves payouts, so only someone else who does can remove them."
        end

        staff.update!(removed_at: @now, removed_by: @by, approves_payouts: false)
        user = staff.user
        user&.update!(roles: user.roles - %w[admin], sign_ins_ended_at: @now) unless StaffMember.active_user?(user)
      end
      staff
    end

    private

    # Two people who approve payouts taking it from each other, or removing each other, at the same moment
    # wait here: the second finds they no longer approve, so one is always left.
    def one_at_a_time(staff)
      StaffMember.transaction do
        StaffMember.where(approves_payouts: true).order(:id).lock.load
        staff.reload
        yield
      end
    end
  end
end
