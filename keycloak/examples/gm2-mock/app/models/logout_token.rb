# frozen_string_literal: true

class LogoutToken < ApplicationRecord
  class Replayed < StandardError; end

  # Records the token's jti; raises Replayed if it was already used. The unique index makes this
  # hold across processes and threads too.
  def self.use!(jti:, remember_until:)
    where('remember_until < ?', Time.current).delete_all
    create!(jti: jti, remember_until: remember_until)
  rescue ActiveRecord::RecordNotUnique
    raise Replayed, "logout token #{jti} was already used"
  end
end
