# frozen_string_literal: true

class HomeController < ApplicationController
  def index
    @sessions = %w[admin user].index_with { |key| load_app_session(key) }
  end
end
