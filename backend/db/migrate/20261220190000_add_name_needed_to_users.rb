# A login moved from v1 with no name was given the part of its email before the "@"; it is asked for a
# real name at its first sign-in (docs/migration/v1-findings.md, 9.14).
class AddNameNeededToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :name_needed, :boolean, default: false, null: false
  end
end
