# frozen_string_literal: true

# 管理画面 (client gm2-admin). Its GM2 session is separate from the user screen's, but both belong
# to the same GM2 user and the same Keycloak session.
class AdminController < ApplicationController
  before_action { require_login!('admin') }

  def index; end

  def group
    @group_id = params[:id]
  end
end
