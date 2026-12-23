# frozen_string_literal: true

require "spec_helper"

return unless defined?(Async::HTTP::Internet)

describe Async::HTTP::Internet do
  include_context "HTTP request subscriptions"

  let(:url) { "#{FakeWeb.url}/?lang=ruby" }

  def with_internet
    Sync do
      internet = Async::HTTP::Internet.new
      yield internet
    ensure
      internet&.close
    end
  end

  it "inspects requests and preserves the response stream" do
    with_internet do |internet|
      response = internet.post("#{FakeWeb.url}/data?lang=ruby", {"x-custom" => "value"}, "author=Matz")
      expect(response.status).to eq 201
      expect(response.read).to eq "Created"
    end

    expect_attempt(client: :async_http, method: :post, path: "/data?lang=ruby", status: 201)
  end

  it "skips inactive subscriptions" do
    before_subscription.default_enabled = false
    after_subscription.default_enabled = false
    with_internet do |internet|
      expect(internet.get(url).read).to eq "OK"
    end
    expect(captured_requests).to be_empty
    expect(captured_outcomes).to be_empty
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
