# frozen_string_literal: true

if defined?(ActiveSupport) && ActiveSupport.respond_to?(:on_load)
  ActiveSupport.on_load(:action_cable) do
    require "isolator/adapters/websockets/action_cable"
  end
end
