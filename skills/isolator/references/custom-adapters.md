# Cover missing I/O

Reproduce the unchecked call with a local receiver. First rule out disabled adapters, ignore rules, execution context and load order. Trace the installed library to the method that actually dispatches. Choose one interception point per path to avoid double checks and duplicate sends.

## New kind of operation

Use an Isolator adapter when the operation should be checked in transactions and the runner sandbox. For example, suppose an application has a non-HTTP gateway with an instance method `publish(topic, payload)`.

```ruby
class PublishAdapter < Isolator::Adapter
  module Extension
    def publish(topic, ...)
      PublishAdapter.check(topic)
      super
    end
  end

  def self.install
    EventGateway.prepend(Extension)
  end

  attr_reader :topic

  def initialize(topic)
    @topic = topic
  end

  def details = "Publishing an event"
end

Isolator.register_adapter(:publish, PublishAdapter) if defined?(EventGateway)
```

Pass only what the operation needs. `super` forwards the original arguments and block. For class methods prepend to the singleton class. Registration installs once and the ID must be unique. Load optional integrations after the target is available.

For a reloadable Rails target, keep the adapter class in a file loaded once. Replace the registration above with `Isolator.register_adapter(:publish, PublishAdapter, install: false)` and call `PublishAdapter.install` in `Rails.application.config.to_prepare`. Make installation safe to repeat on the same target.

For a check with its own trigger, inspect the bundled `lib/isolator/ssrf/adapter.rb`. Its class method checks global and adapter toggles before allocating an operation. The instance method checks `ignored?` and calls `notify`. Overriding both methods also takes responsibility for sandbox behavior.

## Missing HTTP transport

Extend TrafficInspector so the existing HTTP and SSRF subscribers can both see the attempt. Here is an app-local example for `Curl::Easy#http_get` and `#http_post` in Curb 1.0.9. Load it once after Curb and TrafficInspector. Confirm the method paths in the bundled version first.

```ruby
require "uri"
require "traffic_inspector"

module InspectCurb
  def http_get(...)
    inspect_transfer(:get) { super }
  end

  def http_post(...)
    inspect_transfer(:post) { super }
  end

  private

  def inspect_transfer(method)
    return yield unless TrafficInspector.active?

    uri = URI.parse(url)
    return yield unless uri.is_a?(URI::HTTP)

    request = TrafficInspector::Request.new(
      method:, scheme: uri.scheme, host: uri.hostname, port: uri.port,
      path: uri.request_uri, client: :curb
    )
    TrafficInspector.instrument(request, status: ->(_) { response_code }) { yield }
  end
end

Curl::Easy.prepend(InspectCurb) if defined?(Curl::Easy)
```

This app-local wrapper does not add `:curb` to `TrafficInspector.active_adapters`. Confirm coverage with a subscriber. Aliases such as `get`, direct `perform`, custom verbs, automatic redirects and `Curl::Multi` need separate verification. Avoid wrapping a second layer that these methods already call.

## Verify dispatch

- Compare GET and POST against a local receiver with the wrapper enabled and disabled. Verify method, path, query, status, body, return value, blocks and error propagation.
- With raising enabled, expect zero requests inside a transaction and in a sandboxed runner. Outside those checks, expect one request for one allowed call. Count at the receiver even if you saw only one notification.
- For HTTP, also check an unfiltered request with the SSRF adapter enabled. Verify [filtering](http-and-ssrf.md) independently of the transaction check.
- Revisit optional loading and Rails reloads. Report the methods and versions actually exercised.
