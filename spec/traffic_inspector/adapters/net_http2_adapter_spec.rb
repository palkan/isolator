# frozen_string_literal: true

require "spec_helper"

describe NetHttp2::Client do
  let(:listener) { TCPServer.new("127.0.0.1", 0) }
  let(:port) { listener.addr[1] }
  let(:client) { described_class.new("http://127.0.0.1:#{port}", connect_timeout: 2) }
  let(:requests) { Queue.new }

  around do |example|
    server_thread = Thread.new do
      socket = listener.accept
      connection = HTTP2::Server.new
      connection.on(:frame) { |bytes| socket.write(bytes) }
      connection.on(:stream) do |stream|
        stream.on(:half_close) do
          requests << true
          stream.headers({":status" => "200", "content-type" => "text/plain"}, end_stream: false)
          stream.data("OK", end_stream: true)
        end
      end
      loop { connection << socket.readpartial(16_384) }
    rescue IOError, Errno::ECONNRESET
    ensure
      socket&.close
    end

    example.run
  ensure
    client.close
    listener.close
    server_thread.join
  end

  it "inspects synchronous requests and responses", enabled: true do
    response = client.call(:post, "/data", params: {lang: "ruby"}, body: "author=Matz",
      headers: {"x-custom" => "value"}, timeout: 2)

    expect(response.body).to eq "OK"
    expect(requests.size).to eq 1
    expect(TrafficInspector.data.size).to eq 1
    item = TrafficInspector.data.first
    expect(item.request.to_h).to include(host: "127.0.0.1", port: port,
      method: "POST", query: "/data?lang=ruby", body: "author=Matz",
      headers: include("x-custom" => "value"))
    expect(item.response.to_h).to include(status: 200, body: "OK", timing: 0.0006)
  end

  it "inspects asynchronous requests and preserves callbacks", enabled: true do
    chunks = Queue.new
    %w[ruby other].each do |lang|
      request = client.prepare_request(:get, "/", params: {lang: lang})
      request.on(:body_chunk) { |chunk| chunks << chunk }
      client.call_async(request)
    end
    client.join(timeout: 2)

    expect([chunks.pop(true), chunks.pop(true)]).to eq ["OK", "OK"]
    expect(TrafficInspector.data.map { |item| item.request.query }).to eq ["/?lang=ruby", "/?lang=other"]
    expect(TrafficInspector.data.map { |item| item.response.to_h }).to all(include(status: 200, body: "OK", timing: 0.0006))
  end

  it "does not store disabled requests" do
    expect(client.call(:get, "/", timeout: 2).body).to eq "OK"
    expect(TrafficInspector.data).to be_empty
  end

  it "blocks requests within a transaction" do
    User.transaction do
      User.first
      expect { client.call(:get, "/", timeout: 2) }.to raise_error(Isolator::HTTPError, %r{GET 127\.0\.0\.1:#{port}/})
    end
    expect(requests).to be_empty
  end
end
