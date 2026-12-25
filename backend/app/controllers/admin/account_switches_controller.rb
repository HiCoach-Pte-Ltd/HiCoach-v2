module Admin
  # Switching a whole account off and on again, and correcting its name, from the person's page
  # (Admin::AccountSwitches, Admin::Names).
  class AccountSwitchesController < BaseController
    # Said when the account is off but something it had booked is still open (SwitchedOff keeps
    # trying; the Account card says what is left).
    LEFT = "Some of its bookings couldn't be cancelled just now. HiCoach keeps trying; look again in a few minutes.".freeze

    # POST /admin/accounts/:account_id/switch {reason, booked}: booked is what the page said is cancelled
    def create
      act do
        booked = SwitchedOff::Booked.new(user, now: Time.current)
        booked.refuse_more_than!(text_param(:booked))
        AccountSwitches.off(user, reason: text_param(:reason), by: current_staff, now: Time.current)
        off = [ "#{user.name}'s account is switched off.", booked.done_line ].compact.join(" ")
        SwitchedOff::Booked.new(user, now: Time.current).left_line ? { alert: "#{off} #{LEFT}" } : { notice: off }
      end
    end

    # DELETE /admin/accounts/:account_id/switch
    def destroy
      act { AccountSwitches.on(user, by: current_staff, now: Time.current) && { notice: "#{user.name}'s account is switched on again." } }
    end

    # POST /admin/accounts/:account_id/switch/sign_out: out on every phone and browser, and nothing cancelled.
    def sign_out
      act do
        AccountSwitches.sign_out(user, by: current_staff, now: Time.current)
        { notice: "#{user.name} is signed out on every phone. Nothing was cancelled." }
      end
    end

    # POST /admin/accounts/:account_id/switch/name {name, reason}
    def name
      act do
        old = user.name
        Names.correct(user, name: text_param(:name), reason: text_param(:reason), by: current_staff, now: Time.current)
        { notice: "#{old} is now #{user.name}." }
      end
    end

    # POST /admin/accounts/:account_id/switch/cover {lesson_id | place_id}: HiCoach pays the coach for a
    # lesson, or a place in a class, the account isn't charged for while it is off (SwitchedOff.cover).
    def cover
      subject = params[:place_id] ? GroupClassPlace.where(payer: user).find(params[:place_id]) : Lesson.where(payer: user).find(params[:lesson_id])
      act do
        charge = SwitchedOff.cover(subject, by: current_staff, now: Time.current)
        { notice: "HiCoach has paid #{charge.occasion.coach_profile.user.name} #{Copy.money(charge.fee.coach_receives_cents(charge.amount_cents))} " \
                  "for the #{charge.noun}. #{user.name} still owes #{Copy.money(charge.amount_cents)}." }
      end
    end

    private

    # Only someone who has a page in the panel: a coach, or a student (Admin::Students).
    def user = @user ||= coach&.user || Students.all.find(params[:account_id])

    def coach = @coach ||= CoachProfile.includes(:user).find_by(user_id: params[:account_id])

    def page = coach ? admin_coach_path(coach, anchor: "account") : admin_student_path(user, anchor: "account")

    # The block's flash, or what was refused.
    def act
      redirect_to page, **yield
    rescue Refused => e
      redirect_to page, **refusal(e)
    end
  end
end
