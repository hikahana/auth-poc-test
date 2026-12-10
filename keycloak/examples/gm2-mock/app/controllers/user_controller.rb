# frozen_string_literal: true

# ユーザー画面 (client gm2-user). MVP: 実行委員 only, like every screen.
class UserController < ApplicationController
  before_action { require_login!('user') }

  def index; end

  def application
    @application_id = params[:id]
  end
end
