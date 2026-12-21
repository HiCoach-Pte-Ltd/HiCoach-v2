# A package link the student made for themself from the coach's booking page (spec, "Buying a package from the
# coach's booking page"; Joshua, 21 Dec 2026), not one the coach sent: it is bought as any link is, and the
# coach's list of links sent leaves it out until it is bought.
class AddFromBookingPageToPackageLinks < ActiveRecord::Migration[8.1]
  def change
    add_column :package_links, :from_booking_page, :boolean, default: false, null: false
  end
end
