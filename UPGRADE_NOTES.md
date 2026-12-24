# Upgrading from Isolator 1.x to 2.0

Isolator 2 requires Ruby 3.4 or later. If you use Rails, upgrade to Rails 8.0 or later first.
Stay on Isolator 1.x if you need an earlier version of either.

## HTTP requests

Isolator bundles [Traffic Inspector](README.md#traffic-inspector), the successor to [Sniffer](https://github.com/aderyabin/sniffer).
Remove Sniffer configuration used only by Isolator, including settings that force prepend mode.

- Load your HTTP clients before Isolator. For clients loaded later, call `TrafficInspector.activate`. Check coverage with `TrafficInspector.active_adapters`.
- The `:http` adapter now covers WebMock stubs and VCR replays. Remove references to `Isolator.adapters.webmock`. Disabling `:http` also disables checks for real requests.
- Review `webmock:` entries in `.isolator_todo.yml` and `.isolator_ignore.yml`. Move a rule to `http:` only if it should also apply to real requests at that call site.
- Update HTTP `ignore_if` blocks to accept a `TrafficInspector::Request`. Use `request.client == :webmock` to target WebMock stubs.

## Custom adapters

Replace the `Isolator.isolate` DSL with a subclass of `Isolator::Adapter` and register it with `Isolator.register_adapter`.

- Implement `.install` to attach your wrapper. Call the adapter's `.check` before the original operation.
- Move `details_message` and `exception_class` into instance methods named `#details` and `#exception_class`.
- Remove calls to `Isolator.remove_adapter`. Use `disable!` to pause checks. For reloadable Rails classes, register once with `install: false` and call `.install` in `to_prepare`.

See [Custom Adapters](README.md#custom-adapters) for a complete example.

## Reporting violations

Replace `config.send_notifications` with [`config.report`](README.md#reporting-violations).
Isolator no longer loads `uniform_notifier`. Remove it from your Gemfile if nothing else uses it.

The reporter receives the exception with its filtered backtrace. To forward only the message, use `exception.message`.

## Backtrace filters

Custom `config.backtrace_filter` callables now receive `Thread::Backtrace::Location` objects.
Use `frame.to_s` to keep matching formatted strings, or match `frame.path`, `frame.lineno`, and `frame.base_label` directly.

Isolator applies `config.backtrace_limit` after filtering. The default is five frames.
If your filter used to return more than five frames, increase the limit or set it to `nil` to keep all matches.
See [Filtering backtraces](README.md#filtering-backtraces).
