# frozen_string_literal: true

require "spec_helper"

describe NetHttp2::Client do
  include_context "HTTP request subscriptions"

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

  it "inspects synchronous requests and responses" do
    response = client.call(:post, "/data", params: {lang: "ruby"}, body: "author=Matz",
      headers: {"x-custom" => "value"}, timeout: 2)

    expect(response.body).to eq "OK"
    expect(requests.size).to eq 1
    expect_attempt(client: :net_http2, method: :post, path: "/data?lang=ruby", status: 200, port: port)
  end

  it "inspects asynchronous requests and preserves callbacks" do
    chunks = Queue.new
    %w[ruby other].each do |lang|
      request = client.prepare_request(:get, "/", params: {lang: lang})
      request.on(:body_chunk) { |chunk| chunks << chunk }
      client.call_async(request)
    end
    client.join(timeout: 2)

    expect([chunks.pop(true), chunks.pop(true)]).to eq ["OK", "OK"]
    expect(captured_requests.map(&:request_uri)).to eq ["/?lang=ruby", "/?lang=other"]
    expect(captured_outcomes.map { |_, outcome| outcome.status }).to eq [200, 200]
  end

  it "skips inactive subscriptions" do
    before_subscription.disable!
    after_subscription.disable!
    expect(client.call(:get, "/", timeout: 2).body).to eq "OK"
    expect(captured_requests).to be_empty
    expect(captured_outcomes).to be_empty
  end

  it "blocks requests within a transaction" do
    User.transaction do
      User.first
      expect { client.call(:get, "/", timeout: 2) }.to raise_error(Isolator::HTTPError, %r{GET 127\.0\.0\.1:#{port}/})
    end
    expect(requests).to be_empty
  end
end
