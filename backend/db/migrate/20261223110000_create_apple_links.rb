# What HiCoach needs to end a person's Sign in with Apple when they close their account (Identity::AppleLinks).
class CreateAppleLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :apple_links, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true, index: false
      t.string :client_id, null: false
      t.text :refresh_token, null: false
      t.timestamps
    end
    add_index :apple_links, %i[user_id client_id], unique: true
  end
end
