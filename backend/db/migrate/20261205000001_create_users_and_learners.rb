class CreateUsersAndLearners < ActiveRecord::Migration[8.1]
  def change
    enable_extension "pgcrypto" unless extension_enabled?("pgcrypto")

    create_table :users, id: :uuid do |t|
      t.string :email, null: false
      t.string :name, null: false
      # Devise database_authenticatable. Nullable: Google and Apple logins have no password.
      t.string :encrypted_password
      t.string :google_uid
      t.string :apple_uid
      t.text :roles, array: true, null: false, default: []
      t.timestamps
    end
    add_index :users, :email, unique: true
    add_index :users, :google_uid, unique: true
    add_index :users, :apple_uid, unique: true

    create_table :learners, id: :uuid do |t|
      t.string :name, null: false
      t.references :user, type: :uuid, null: true, foreign_key: true
      t.timestamps
    end

    create_table :guardian_links, id: :uuid do |t|
      t.references :parent, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.timestamps
    end
    add_index :guardian_links, [ :parent_id, :learner_id ], unique: true
  end
end
