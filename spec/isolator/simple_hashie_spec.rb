# frozen_string_literal: true

require "spec_helper"

RSpec.describe Isolator::SimpleHashie do
  subject(:hashie) { described_class.new.merge!("http" => :sniffer) }

  it "reads and writes keys via accessors" do
    hashie.http = :webmock

    expect(hashie.http).to eq :webmock
    expect(hashie).to eq("http" => :webmock)
  end

  it "responds to accessors of the existing keys" do
    expect(hashie).to respond_to(:http, :http=)
    expect(hashie).not_to respond_to(:sidekiq)
    expect(hashie).not_to respond_to(:sidekiq=)
  end
end
