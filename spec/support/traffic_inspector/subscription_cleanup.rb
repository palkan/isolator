# frozen_string_literal: true

RSpec.configure do |config|
  config.before(standalone_traffic_inspector: true) do
    allow(TrafficInspector::Subscriptions::Shared).to receive(:callbacks).and_return(TrafficInspector::Subscriptions::EMPTY)
    allow(TrafficInspector).to receive(:subscriptions).and_return(TrafficInspector::Subscriptions.new)
  end

  config.before do
    @traffic_inspector_subscriptions = []
    allow(TrafficInspector).to receive(:subscribe).and_wrap_original do |subscribe, *args, **kwargs, &block|
      subscribe.call(*args, **kwargs, &block).tap { |subscription| @traffic_inspector_subscriptions << subscription }
    end
  end

  config.after do
    @traffic_inspector_subscriptions&.each(&:unsubscribe)
  end
end
