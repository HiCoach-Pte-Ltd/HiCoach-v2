# The browser sign-ins that have ended by signing out (EndedWebSignIn). No foreign key: adding one would lock the
# users table for a moment.
class CreateEndedWebSignIns < ActiveRecord::Migration[8.1]
  def change
    create_table :ended_web_sign_ins, id: :uuid do |t|
      t.uuid :user_id, null: false
      t.string :sign_in, null: false, index: { unique: true }
      t.datetime :created_at, null: false
    end
  end
end
