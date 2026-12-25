module Admin
  # Letting packages renew by themselves, and stopping it (RenewalSwitch). Staff who approve payouts only, as it
  # decides what students' cards pay. Raises Admin::Refused.
  module RenewalSwitches
    def self.turn_on!(staff:, reason:, now:)
      check!(staff)
      reason = reason.to_s.strip
      raise Refused, "Write what Airwallex agreed to, and when." if reason.empty?
      raise Refused, "Keep it under #{RenewalSwitch::REASON_MAX} characters." if reason.length > RenewalSwitch::REASON_MAX
      raise Refused, "Automatic renewal is on already." if RenewalSwitch.on?

      # Those that reached their last hour while it was off stop first, in case their own job was missed: none is
      # charged for now.
      Packages::Renew.sweep(now: now)
      RenewalSwitch.create!(reason: reason, started_by: staff, started_at: now)
    rescue ActiveRecord::RecordNotUnique
      raise Refused, "Automatic renewal is on already."
    end

    def self.turn_off!(staff:, now:)
      check!(staff)
      ended = RenewalSwitch.transaction { RenewalSwitch.standing.lock.each { _1.update!(ended_at: now, ended_by: staff) } }
      raise Refused, "Automatic renewal is off already." if ended.empty?
    end

    def self.check!(staff)
      raise Refused, "Only staff who approve payouts can turn automatic renewal on or off." unless StaffMember.approves_payouts?(staff)
    end
    private_class_method :check!
  end
end
