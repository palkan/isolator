# Setup and troubleshooting

## Establish what the app loads

Isolator 2 supports Ruby 3.4+ and Rails 8+. For a new development and test installation, place this after the libraries to inspect.

```ruby
group :development, :test do
  gem "isolator"
end
```

Check which groups the target process actually loads. A production runner may use [selective loading](runner.md). Reproduce transaction problems in the failing process or a test. The runner adds its own sandbox.

```ruby
p Isolator.adapters.transform_values(&:enabled?)
p TrafficInspector.active_adapters if defined?(TrafficInspector)
p [Isolator.enabled?, Isolator.sandbox?, Isolator.config.raise_exceptions?]
```

- Missing adapter? Check require order. `require "isolator/core"` skips automatic discovery, transaction tracking integrations, plugins and the Railtie. For Sidekiq 8.1 in tests, load Sidekiq and call `Sidekiq.testing!(:fake)` before loading Isolator.
- Missing HTTP transport? Rails checks again after initialization. Call `TrafficInspector.activate` after loading late clients or test helpers. Confirm the specific request reaches a subscriber. See [HTTP](http-and-ssrf.md).
- No transaction detected? Inspect `Isolator.within_transaction?` and `Isolator.current_transactions` at dispatch. Run a real query in the transaction to materialize it. Fixture wrappers may be excluded. See [transactions](transactions.md).
- No exception? Inspect [ignores](ignores.md), global and adapter toggles, the reporter and rescue paths. Isolator raises by default when `RAILS_ENV` or `RACK_ENV` is `test`. Elsewhere, ordinary checks can be silent with no logger or reporter.

## Get a temporary trace

Rails exposes the same settings through `config.isolator` and `Isolator.config`. In a disposable test process, wrap the failing call to emit one JSON object per reported violation on stderr. Preserve the existing reporter.

```ruby
require "json"

config = Isolator.config
previous = config.report
begin
  config.report = lambda do |error|
    warn JSON.generate(type: error.class.name, message: error.message, backtrace: error.backtrace)
    previous&.call(error)
  end
  reproduce_failure
ensure
  config.report = previous
end
```

Replace `reproduce_failure` with the app call. This setting is process-wide. Use synthetic data or omit the message if it could expose URLs, job arguments or mail details. The sandbox raises directly, bypassing the reporter.

For transaction transitions, set `ISOLATOR_DEBUG=true` for one run. Debug lines go to stdout, so keep this separate from commands whose stdout you parse. Increase `ISOLATOR_BACKTRACE_LENGTH` for debug frames. For violation frames use `backtrace_limit` and `backtrace_filter`, which receives Ruby backtrace locations.
