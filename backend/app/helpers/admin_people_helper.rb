# Links from the admin panel's lists and pages to the page of the person named.
module AdminPeopleHelper
  # The person's name, linked to their coach page or their student page. Someone on the staff list who isn't a
  # coach has neither (Admin::Students.all), so only their name shows.
  def person_link(user, **html)
    link_to_if (path = person_path(user)), user.name, path, html
  end

  # " Ask Sam Ong or Wei Ling." after a line that says only staff named to approve payouts can do something. One who
  # hasn't signed in yet has no name, so their email shows. Nothing while nobody is named.
  def ask_an_approver
    who = StaffMember.active.where(approves_payouts: true).includes(:user).map { _1.user&.name || _1.email }.sort
    " Ask #{who.to_sentence(two_words_connector: " or ", last_word_connector: " or ")}." if who.any?
  end

  # "tell them in WhatsApp" for someone the app doesn't tell; by email while HiCoach has no number of theirs.
  def tell_them(user) = "tell them #{user.whatsapp_number.present? ? "in WhatsApp" : "by email"}"

  private

  def person_path(user)
    if user.has_role?("coach") then user.coach_profile && admin_coach_path(user.coach_profile)
    elsif !on_staff_list?(user) then admin_student_path(user)
    end
  end

  # Read once for the page: a list can name a hundred people.
  def on_staff_list?(user)
    @staff_list_ids ||= StaffMember.active.where.not(user_id: nil).pluck(:user_id).to_set
    @staff_list_ids.include?(user.id)
  end
end
