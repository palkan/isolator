# frozen_string_literal: true

require "spec_helper"

describe "ActionCable adapter" do
  before do
    allow(Isolator).to receive(:within_transaction?) { true }
  end

  it "passes the broadcast message and coder to ignore predicates" do
    adapter = Isolator.adapters.action_cable
    observed = []
    predicate = adapter.ignore_if do |channel, message, coder:|
      observed << [channel, message, coder]
      false
    end.last

    expect { ActionCable::Server::Base.new.broadcast("channel", "message", coder: nil) }.to raise_error(Isolator::WebsocketError)
    expect(observed).to eq [["channel", "message", nil]]
  ensure
    adapter.ignores.delete(predicate)
  end

  describe "#broadcast" do
    specify do
      expect { ActionCable::Server::Base.new.broadcast("channel", "message") }.to raise_error(Isolator::WebsocketError, /channel/)
    end
  end
end
