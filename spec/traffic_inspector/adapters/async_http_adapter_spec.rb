# frozen_string_literal: true

require "spec_helper"

return unless defined?(Async::HTTP::Internet)

describe Async::HTTP::Internet do
  let(:url) { "#{FakeWeb.url}/?lang=ruby" }

  def with_internet
    Sync do
      internet = Async::HTTP::Internet.new
      yield internet
    ensure
      internet&.close
    end
  end

  it "inspects requests and preserves the response stream", enabled: true do
    with_internet do |internet|
      TrafficInspector.enable!
      response = internet.post("#{FakeWeb.url}/data?lang=ruby", {"x-custom" => "value"}, "author=Matz")
      expect(response.status).to eq 201
      expect(response.read).to eq "Created"
    end

    expect(TrafficInspector.data.size).to eq 1
    item = TrafficInspector.data.first
    expect(item.request.to_h).to include(host: "127.0.0.1", port: FakeWeb.port,
      method: "POST", query: "/data?lang=ruby", body: "author=Matz",
      headers: include("x-custom" => "value"))
    expect(item.response.to_h).to include(status: 201, body: "Created", timing: 0.0006)
  end

  it "does not store disabled requests" do
    with_internet do |internet|
      expect(internet.get(url).read).to eq "OK"
    end
    expect(TrafficInspector.data).to be_empty
  end

  it "blocks a request within a transaction" do
    expect {
      with_internet do |internet|
        User.transaction do
          User.first
          expect { internet.get(url) }.to raise_error(Isolator::HTTPError, %r{GET 127\.0\.0\.1:#{FakeWeb.port}/\?lang=ruby})
        end
      end
    }.not_to change { FakeWeb.requests.size }
  end
end
