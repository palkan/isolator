# frozen_string_literal: true

require "spec_helper"

describe Net::HTTP do
  def get_request
    uri = URI.parse("#{FakeWeb.url}/?lang=ruby&author=matz")
    Net::HTTP.get(uri)
  end

  def get_request_dynamic_params
    uri = URI.parse("#{FakeWeb.url}/")
    uri.query = URI.encode_www_form(lang: "ruby", author: "matz")
    Net::HTTP.get(uri)
  end

  def post_request
    uri = URI.parse("#{FakeWeb.url}/data?lang=ruby")
    http = Net::HTTP.new(uri.host, uri.port)
    request = Net::HTTP::Post.new(uri.request_uri)
    request.set_form_data("author" => "Matz")
    http.request(request)
  end

  def post_json
    uri = URI.parse("#{FakeWeb.url}/json")
    hash = {"lang" => "Ruby", "author" => "Matz"}
    http = Net::HTTP.new(uri.host, uri.port)
    request = Net::HTTP::Post.new(uri.request_uri, "Content-Type" => "text/json")
    request.body = JSON.generate(hash)
    http.request(request)
  end

  it_behaves_like "an inspected HTTP client", :net_http

  context "with internal retries" do
    include_context "HTTP request subscriptions"

    let(:http) { Net::HTTP.new("127.0.0.1", FakeWeb.port) }

    def fail_response_reads(count)
      reads = 0
      allow(Net::HTTPResponse).to receive(:read_new).and_wrap_original do |original, *args|
        # Wait for FakeWeb to record the request before simulating a lost response.
        response = original.call(*args)
        reads += 1
        raise EOFError if reads <= count
        response
      end
    end

    it "reports one outcome and resets the count for the next request" do
      fail_response_reads(1)
      http.max_retries = 2
      http.start do
        2.times { expect(http.get("/").body).to eq "OK" }
      end

      expect(captured_requests.size).to eq 2
      expect(captured_outcomes.map { |_, outcome| outcome.retry_count }).to eq [1, 0]
    end

    it "reports all retries when the last attempt fails" do
      fail_response_reads(3)
      http.max_retries = 2

      expect { http.get("/") }.to raise_error(EOFError)

      expect(captured_requests.size).to eq 1
      expect(captured_outcomes.map(&:last)).to contain_exactly(
        have_attributes(exception_class: EOFError, retry_count: 2)
      )
    end
  end

  it "leaves the chunked body for the caller to read" do
    events = []
    TrafficInspector.around_request do |request, &dispatch|
      events << :enter
      dispatch.call
      events << :exit
    end
    TrafficInspector.after_request { |request, outcome| events << outcome.status }
    body = +""

    Net::HTTP.get_response(URI("#{FakeWeb.url}/stream")) do |response|
      events << :reading
      response.read_body { |chunk| body << chunk }
    end

    expect(body).to eq "firstsecond"
    expect(events).to eq [:enter, :reading, :exit, 200]
  end

  it "preserves an exception raised while consuming a response" do
    outcomes = []
    TrafficInspector.after_request { |request, outcome| outcomes << outcome }
    failure = RuntimeError.new("consumer failed")

    expect {
      Net::HTTP.get_response(URI("#{FakeWeb.url}/stream")) do |response|
        response.read_body { raise failure }
      end
    }.to raise_error(RuntimeError) { |error| expect(error).to equal(failure) }
    expect(outcomes.map(&:exception_class)).to eq [RuntimeError]
  end
end
