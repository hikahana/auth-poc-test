# Back-Channel Logout tokens already acted on, by jti, so a captured token cannot be sent again
# (Back-Channel Logout 1.0 §2.6). Rows are kept only while the token would still be accepted.
class CreateLogoutTokens < ActiveRecord::Migration[6.1]
  def change
    create_table :logout_tokens do |t|
      t.string :jti, null: false
      t.datetime :remember_until, null: false
      t.timestamps
    end
    add_index :logout_tokens, :jti, unique: true
    add_index :logout_tokens, :remember_until
  end
end
