# frozen_string_literal: true

require "spec_helper"

describe EventMachine do
  let(:client) { EventMachine.new }
  let(:headers) { {"accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3", "accept" => "*/*", "user-agent" => "Ruby", "host" => "127.0.0.1:#{FakeWeb.port}"} }

  let(:get_request) {
    EventMachine.run {
      http = EventMachine::HttpRequest.new(FakeWeb.url.to_s).get query: {"lang" => "ruby", "author" => "matz"},
        head: headers
      http.callback {
        EventMachine.stop
      }
    }
  }

  let(:post_request) do
    EventMachine.run {
      http = EventMachine::HttpRequest.new("#{FakeWeb.url}/data").post query: {"lang" => "ruby"}, body: "author=Matz"
      http.callback {
        EventMachine.stop
      }
    }
  end

  let(:post_json) do
    EventMachine.run {
      http = EventMachine::HttpRequest.new("#{FakeWeb.url}/json").post head: {"Content-Type" => "application/json; charset=UTF-8"},
        body: JSON.generate({"lang" => "Ruby", "author" => "Matz"})
      http.callback {
        EventMachine.stop
      }
    }
  end

  it_behaves_like "an inspected HTTP client", "eventmachine"
end
