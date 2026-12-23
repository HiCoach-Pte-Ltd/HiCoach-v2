# Links from the admin panel's lists and pages to the page of the person named.
module AdminPeopleHelper
  # The person's name, linked to their coach page or their student page. Someone on the staff list who isn't a
  # coach has neither (Admin::Students.all), so only their name shows.
  def person_link(user, **html)
    link_to_if (path = person_path(user)), user.name, path, html
  end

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
