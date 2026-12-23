# frozen_string_literal: true

require "spec_helper"

describe "HTTP connection timing" do
  let(:listener) { TCPServer.new("127.0.0.1", 0) }
  let(:url) { "http://127.0.0.1:#{listener.addr[1]}/" }
  let(:violation) { RuntimeError.new("blocked") }

  before do
    TrafficInspector.before_request { raise violation }
  end

  after { listener.close }

  def expect_blocked(&request)
    expect(&request).to raise_error(RuntimeError) { |error| expect(error).to equal(violation) }
  end

  it "blocks Net::HTTP after TCP connect and before sending request bytes" do
    expect_blocked { Net::HTTP.get(URI(url)) }
    socket = listener.accept_nonblock
    expect(socket.wait_readable(2)).to be_truthy
    expect(socket.read_nonblock(1, exception: false)).to be_nil
  ensure
    socket&.close
  end

  clients = {
    "HTTPClient" => ->(url) { HTTPClient.new.get(url) },
    "Excon" => ->(url) { Excon.get(url) },
    "Ethon" => ->(url) {
      easy = Ethon::Easy.new
      easy.http_request(url, :get)
      easy.perform
    },
    "Typhoeus" => ->(url) { Typhoeus.get(url) },
    "HTTPX" => ->(url) { HTTPX.get(url) },
    "Net::HTTP2" => ->(url) { NetHttp2::Client.new(url).call(:get, "/") }
  }
  clients["HTTP.rb"] = ->(url) { HTTP.get(url) } if defined?(HTTP::Client)
  if defined?(Async::HTTP::Internet)
    clients["Async::HTTP"] = ->(url) {
      Sync do
        internet = Async::HTTP::Internet.new
        internet.get(url)
      ensure
        internet&.close
      end
    }
  end

  clients.each do |name, get|
    it "blocks #{name} before TCP connect" do
      expect_blocked { get.call(url) }
      expect(listener.accept_nonblock(exception: false)).to eq :wait_readable
    end
  end
end
