# A closed account keeps its email on its lessons and money records, and the same person may start a new, empty account
# with it (Identity::SocialLogin). Only one account that isn't closed has an email.
class LetAClosedAccountsEmailStartAgain < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :users, :email, unique: true, where: "closed_at IS NULL", name: "index_users_on_open_email", algorithm: :concurrently
    remove_index :users, :email, unique: true, name: "index_users_on_email", algorithm: :concurrently
  end
end
