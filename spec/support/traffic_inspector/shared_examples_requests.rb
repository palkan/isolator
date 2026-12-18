# frozen_string_literal: true

RSpec.shared_examples "an inspected HTTP client" do |fixture_directory|
  let(:data_first_item) { TrafficInspector.data.first }

  before do
    TrafficInspector.config.logger = nil
  end

  it "logs the request and response", enabled: true do
    logger = instance_double(Logger)
    TrafficInspector.config.logger = logger
    fixture = ResponseFixtures.load("#{fixture_directory}/get_response")
    request = fixture.fetch(:request)
    response = fixture.fetch(:response)
    expected = {
      "host" => request[:host],
      "port" => request[:port],
      "query" => request[:query],
      "method" => request[:method].to_s,
      "request_body" => request[:body].to_s,
      "status" => response[:status],
      "timing" => response[:timing],
      "response_body" => response[:body]
    }
    request[:headers].each { |key, value| expected["rq_#{key.tr("-", "_")}"] = value }
    response[:headers].each { |key, value| expected["rs_#{key.tr("-", "_")}"] = value }

    expect(logger).to receive(:log).with(Logger::DEBUG, kind_of(String)) do |_, json|
      expect(JSON.parse(json).except("rs_date", "rs_server", "rs_connection")).to eq(expected)
    end
    get_request
  end

  it "stores request if enabled", enabled: true do
    expect { get_request }.to change { FakeWeb.requests.size }.by(1)
    expect(TrafficInspector.data.size).to eq(1)
  end

  it "stores GET request correctly", enabled: true do
    get_request
    expect(data_first_item.to_h).to match_yaml_file("#{fixture_directory}/get_response")
  end

  it "stores GET request with dynamic params correctly", enabled: true do
    skip "Not implemented in adapter" unless respond_to?(:get_request_dynamic_params)
    get_request_dynamic_params
    expect(data_first_item.to_h).to match_yaml_file("#{fixture_directory}/get_response_dynamic")
  end

  it "stores POST request correctly", enabled: true do
    post_request
    expect(data_first_item.to_h).to match_yaml_file("#{fixture_directory}/post_response")
  end

  it "stores JSON correctly", enabled: true do
    post_json
    expect(data_first_item.to_h).to match_yaml_file("#{fixture_directory}/json_response")
  end

  it "does not store request if disabled" do
    get_request
    expect(TrafficInspector.data).to be_empty
  end

  it "does not store if storage disabled", enabled: true do
    TrafficInspector.config.store = false
    get_request
    expect(TrafficInspector.data).to be_empty
  end

  context "with url_whitelist", enabled: true do
    it "stores data with matched url" do
      TrafficInspector.config.url_whitelist = /127\.0\.0\.1:#{FakeWeb.port}/
      get_request
      expect(TrafficInspector.data).not_to be_empty
    end

    it "does not store requests with different url" do
      TrafficInspector.config.url_whitelist = /example.com/
      get_request
      expect(TrafficInspector.data).to be_empty
    end
  end

  context "with url_blacklist", enabled: true do
    it "does not store data with matched url" do
      TrafficInspector.config.url_blacklist = /127\.0\.0\.1:#{FakeWeb.port}/
      get_request
      expect(TrafficInspector.data).to be_empty
    end

    it "stores requests with different url" do
      TrafficInspector.config.url_blacklist = /example.com/
      get_request
      expect(TrafficInspector.data).not_to be_empty
    end
  end
end
