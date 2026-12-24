module Admin
  # HiCoach's own promo codes (spec, "Promo codes"): HiCoach bears their discounts, so only the staff named to
  # approve payouts make and stop them; everyone on staff can read the list. A coach's own codes are the
  # coach's, in the app.
  class PromoCodesController < BaseController
    helper_method :limits, :state, :over?

    # GET /promo_codes
    def index
      @today = Time.current.in_time_zone("Asia/Singapore").to_date
      @approver = StaffMember.approves_payouts?(current_staff)
      @codes = PromoCode.hicoach.order(created_at: :desc)
      @used = PromoCodeUse.counted.where(promo_code_id: @codes.map(&:id)).group(:promo_code_id).count
      # What HiCoach has paid coaches for each code so far: the wallet's own rows, less what came off again (rule 16).
      @paid = CoachEarning.where(source: ::PromoCodes::HicoachPays::SOURCES).joins(:lesson).where(lessons: { promo_code_id: @codes.map(&:id) })
                          .group("lessons.promo_code_id").sum(:amount_cents)
      @sports = Sport.order(:name)
      @slugs = CoachProfile.where(id: @codes.flat_map(&:only_coach_ids)).order(:slug).pluck(:id, :slug)
    end

    # POST /promo_codes
    def create
      fields = %i[code kind value weekly weeks coaches lessons_from lessons_to from_time to_time max_uses ends_on]
      code = ::PromoCodes.create_hicoach!(staff: current_staff, sport_ids: Array(params[:sport_ids]).grep(String),
                                          **fields.index_with { text_param(_1) })
      redirect_to admin_promo_codes_path, notice: "#{code.code} is saved."
    rescue Refused => e
      show_again(e.message, field: e.field)
    end

    # DELETE /promo_codes/:id: stops it. It stays on what was booked with it.
    def destroy
      code = PromoCode.hicoach.find(params[:id])
      ::PromoCodes.stop_hicoach!(code, staff: current_staff)
      redirect_to admin_promo_codes_path, notice: "#{code.code} is stopped."
    rescue Refused => e
      redirect_to admin_promo_codes_path, **refusal(e)
    end

    private

    def state(code)
      return "Stopped #{sg_day(code.stopped_at)}" if code.stopped?
      return "Ended" if over?(code)

      "Can be used"
    end

    # Stopped, or past its last day: nobody can type it, so there is nothing to stop.
    def over?(code) = code.stopped? || (code.ends_on.present? && code.ends_on < @today)

    # What the code is limited to, a line for each limit; none is "Every coach, sport, day and time".
    def limits(code)
      lines = []
      lines << "Coaches: #{@slugs.filter_map { |id, slug| slug if code.only_coach_ids.include?(id) }.to_sentence}" if code.only_coach_ids.any?
      lines << "Sports: #{@sports.filter_map { _1.name if code.only_sport_ids.include?(_1.id) }.to_sentence}" if code.only_sport_ids.any?
      if code.lessons_from || code.lessons_to
        lines << "Lessons #{[ ("from #{sg_day(code.lessons_from)}" if code.lessons_from), ("until #{sg_day(code.lessons_to)}" if code.lessons_to) ].compact.join(' ')}"
      end
      if code.from_minute || code.to_minute
        lines << "Starting #{[ ("from #{::PromoCodes.clock(code.from_minute)}" if code.from_minute), ("until #{::PromoCodes.clock(code.to_minute)}" if code.to_minute) ].compact.join(' ')}"
      end
      lines.presence || [ "Every coach, sport, day and time" ]
    end
  end
end
