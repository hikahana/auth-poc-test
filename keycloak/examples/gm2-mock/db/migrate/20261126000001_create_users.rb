# One row per person (spec §6). The key is (oidc_issuer, oidc_subject): every screen logs in
# through the same realm, so the admin and user screens see the same row. Email is data, never the key.
class CreateUsers < ActiveRecord::Migration[6.1]
  def change
    create_table :users do |t|
      t.string :oidc_issuer, null: false
      t.string :oidc_subject, null: false
      t.string :email
      t.string :name
      t.timestamps
    end
    add_index :users, %i[oidc_issuer oidc_subject], unique: true
  end
end
