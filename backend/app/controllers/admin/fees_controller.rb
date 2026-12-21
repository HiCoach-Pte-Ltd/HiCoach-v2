module Admin
  # HiCoach's fee (spec, "Changing the fee"). Everyone on staff reads the fee in force, a change that is
  # coming and every change ever entered. Only the staff named to approve payouts change it or call a
  # change off (Fees::Change refuses anyone else): it changes what every coach is paid.
  class FeesController < BaseController
    BOXES = %i[percent flat package_flat package_hour starts_on].freeze
    # What the page that asks staff to confirm works out both fees on: an S$80 lesson, a 10-hour package.
    EXAMPLE_CENTS = 8_000
    EXAMPLE_PACKAGE = { price_cents: 70_000, hours: 10 }.freeze

    helper_method :state, :before, :entered

    # GET /fees
    def index
      @now = ::Fees.now
      @coming = ::Fees.coming
      @fees = Fee.includes(:entered_by, :cancelled_by).order(starts_at: :desc, created_at: :desc).to_a
      @approver = StaffMember.approves_payouts?(current_staff)
      @told = ::Fees::Told.told(@coming, "fee_change").count if @coming
      @earliest = ::Fees::Change.earliest_day
      # The boxes hold the fee in force, or what staff typed before a refusal or "Go back and edit".
      @boxes = { percent: format("%g", @now.percent_hundredths / 100.0), flat: dollars(@now.flat_cents),
                 package_flat: dollars(@now.package_flat_cents), package_hour: dollars(@now.package_hour_cents) }.merge(typed.compact)
    end

    # GET /fees/new: the change as typed, to confirm. Nothing is saved.
    def new
      @fee = ::Fees::Change.read(staff: current_staff, **typed)
      @now = ::Fees.now
      @typed = typed
      @coaches = ::Fees::Told.coaches.count
      @example_cents = EXAMPLE_CENTS
      @example_package = EXAMPLE_PACKAGE
    rescue Refused => e
      redirect_to admin_fees_path(typed.compact), alert: e.message
    end

    # POST /fees
    def create
      fee = ::Fees::Change.enter!(staff: current_staff, **typed)
      redirect_to admin_fees_path, notice: "Saved. The fee changes on #{sg_day(fee.starts_at)}. Every coach is being told now."
    rescue Refused => e
      redirect_to admin_fees_path(typed.compact), alert: e.message
    end

    # DELETE /fees/:id: calls off a change that hasn't started. Its row stays in the list.
    def destroy
      fee = ::Fees::Change.cancel!(Fee.find(params[:id]), staff: current_staff)
      redirect_to admin_fees_path, notice: "The change for #{sg_day(fee.starts_at)} is cancelled. Every coach is being told now."
    rescue Refused => e
      redirect_to admin_fees_path, alert: e.message
    end

    private

    def typed = BOXES.index_with { text_param(_1) }

    def dollars(cents) = format("%d.%02d", *cents.divmod(100))

    # The fee a row's start day took over from: the one in force just before it.
    def before(fee) = @fees.select { !_1.cancelled? && _1.starts_at < fee.starts_at }.max_by(&:starts_at)

    def entered(fee)
      fee.first? ? "The fee HiCoach started with" : "#{fee.entered_by&.email}, #{sg_time(fee.created_at)}"
    end

    def state(fee)
      return "Cancelled by #{fee.cancelled_by&.email} on #{sg_time(fee.cancelled_at)}" if fee.cancelled?
      return "Coming" if fee == @coming
      return "In force" if fee == @now

      after = @fees.select { !_1.cancelled? && _1.starts_at > fee.starts_at }.min_by(&:starts_at)
      "Ended #{sg_day(after.starts_at)}"
    end
  end
end
