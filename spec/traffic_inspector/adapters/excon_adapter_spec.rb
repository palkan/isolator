# frozen_string_literal: true

require "spec_helper"

describe Excon do
  let(:url) { FakeWeb.url.to_s }
  let(:headers) do
    {
      "accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3",
      "accept" => "*/*",
      "user-agent" => "Ruby",
      "host" => "127.0.0.1:#{FakeWeb.port}"
    }
  end
  let(:get_params) { {path: "/?lang=ruby&author=matz", headers: headers} }
  let(:post_params) do
    {
      path: "/data?lang=ruby",
      body: "author=Matz",
      headers: {"user-agent" => "excon/0.67.0", "accept" => "*/*"}
    }
  end
  let(:json_params) do
    {
      path: "/json",
      body: JSON.generate({"lang" => "Ruby", "author" => "Matz"}),
      headers: {"Content-Type" => "application/json; charset=UTF-8"}
    }
  end

  context "by one-off request" do
    subject { described_class }

    let(:get_request) { subject.get(url, get_params) }
    let(:post_request) { subject.post(url, post_params) }
    let(:post_json) { subject.post(url, json_params) }
    let(:get_request_dynamic_params) { subject.get(url, headers: headers, query: {lang: "ruby", author: "matz"}) }

    it_behaves_like "an inspected HTTP client", :excon
  end

  context "by connection" do
    subject { described_class.new(url) }

    let(:get_request) { subject.get(get_params) }
    let(:post_request) { subject.post(post_params) }
    let(:post_json) { subject.post(json_params) }
    let(:get_request_dynamic_params) { subject.get(headers: headers, query: {lang: "ruby", author: "matz"}) }

    it_behaves_like "an inspected HTTP client", :excon
  end

  it "inspects requests over a Unix socket" do
    requests = []
    TrafficInspector.before_request { |request| requests << request }
    described_class.stub({path: "/info"}, {status: 200})
    connection = described_class.new("unix:///", socket: "/var/run/docker.sock", mock: true)

    expect(connection.get(path: "/info").status).to eq 200
    expect(requests.map(&:to_h)).to match([
      a_hash_including(method: "GET", scheme: "unix", port: nil, path: "/info", client: :excon)
    ])
  ensure
    described_class.stubs.clear
  end
end
