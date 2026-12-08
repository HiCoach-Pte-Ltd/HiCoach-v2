# The WhatsApp number every coach and student gives when they sign up (spec, "Chat, 8 Dec 2026"),
# kept with its country code: "+6591234567". Null for logins made before it was asked for; they are
# asked the next time they open the app or a student page.
class AddWhatsappNumberToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :whatsapp_number, :string
  end
end
