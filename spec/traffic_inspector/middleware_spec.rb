# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector do
  let(:klass) do
    Class.new do
      def request(data_item)
        data_item.request.host = "modified.host"

        yield
      end

      def response(data_item)
        data_item.response.body = "modified"
        yield
      end
    end
  end
  let(:request) do
    TrafficInspector::DataItem::Request.new(
      host: "sample.host", port: 80, query: "/", method: :get, headers: {}, body: ""
    )
  end
  let(:data_item) { TrafficInspector::DataItem.new(request: request) }

  before do
    TrafficInspector.config.middleware { |chain| chain.add klass }
    TrafficInspector.store(data_item)
  end

  after do
    TrafficInspector.config.middleware { |chain| chain.remove klass }
  end

  it "stores the modified request" do
    expect(TrafficInspector.data.last.request.host).to eq "modified.host"
  end

  it "passes responses to middleware" do
    data_item.response = TrafficInspector::DataItem::Response.new(body: "original")
    TrafficInspector.notify_response(data_item)
    expect(data_item.response.body).to eq "modified"
  end
end
