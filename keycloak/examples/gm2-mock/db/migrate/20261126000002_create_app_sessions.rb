# GM2's own session (AUTH-8 / spec §6). It has no expiry of its own: it lives while Keycloak keeps
# accepting the refresh token, and ends when Keycloak refuses one or sends a back-channel logout.
# The browser only holds the id (in the encrypted session cookie); the tokens stay here.
class CreateAppSessions < ActiveRecord::Migration[6.1]
  def change
    create_table :app_sessions, id: :string do |t|
      t.references :user, null: false, foreign_key: true
      t.string :screen, null: false
      t.string :keycloak_sid # the ID token's sid; back-channel logouts name it
      t.text :id_token, null: false
      t.text :access_token, null: false
      t.text :refresh_token, null: false
      t.datetime :access_token_expires_at, null: false
      t.datetime :last_refreshed_at
      t.integer :refresh_count, null: false, default: 0
      t.datetime :ended_at
      t.string :end_reason
      t.timestamps
    end
    add_index :app_sessions, %i[screen keycloak_sid]
  end
end
