# frozen_string_literal: true

module TrafficInspector
  # Each Ractor owns its registrations and legacy configuration.
  class State
    attr_reader :config, :data, :subscriptions

    def initialize
      @config = Config.new
      @data = Data.new
      @subscriptions = Subscriptions.new
    end

    def reset!
      @config = Config.new
      @data.clear
      @subscriptions.clear
    end
  end
end
