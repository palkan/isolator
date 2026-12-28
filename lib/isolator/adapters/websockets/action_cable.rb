# frozen_string_literal: true

class Isolator::Adapters::ActionCable < Isolator::Adapter
  module Extension
    def broadcast(...)
      Isolator::Adapters::ActionCable.check(...)
      super
    end
  end

  def self.install
    ::ActionCable::Server::Base.prepend(Extension)
  end

  attr_reader :channel, :message, :coder

  def initialize(channel, message, coder: ActiveSupport::JSON, **)
    @channel = channel
    @message = message
    @coder = coder
  end

  def exception_class = Isolator::WebsocketError

  def details = "Broadcasting to #{channel}"
end

Isolator.register_adapter(:action_cable, Isolator::Adapters::ActionCable)
