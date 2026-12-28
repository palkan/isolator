# Upgrading from Isolator 1.x to 2.0

Isolator 2 requires Ruby 3.4 or later. If you use Rails, upgrade to Rails 8.0 or later first.
Stay on Isolator 1.x if you need an earlier version of either.

## HTTP requests

Isolator bundles [Traffic Inspector](README.md#traffic-inspector), the successor to [Sniffer](https://github.com/aderyabin/sniffer).
Remove Sniffer configuration used only by Isolator, including settings that force prepend mode.

- Load your HTTP clients before Isolator. For clients loaded later, call `TrafficInspector.activate`. Check coverage with `TrafficInspector.active_adapters`.
- The `:http` adapter now covers WebMock stubs and VCR replays. Remove references to `Isolator.adapters.webmock`. Disabling `:http` also disables checks for real requests.
- Move `webmock:` entries in `.isolator_todo.yml` and `.isolator_ignore.yml` to `http:`. Add `client: webmock` to each [rule](README.md#yaml-rules) that should apply only to WebMock stubs. Without it, a matching real request is also ignored.

## Ignore rules

Keep `.isolator_todo.yml` and `.isolator_ignore.yml`. File paths, line numbers, globs, and YAML aliases still work.
Review entries that relied on partial paths or regular expressions. Isolator now matches the full path using Ruby glob syntax.
Relative paths start at the working directory when the file loads.

| If you used | Use instead |
| --- | --- |
| `user.rb` to match a file in any directory | `"**/user.rb"` or a specific path such as `app/models/user.rb` |
| `app/services/.*_client.rb` as a regexp | `app/services/*_client.rb` |
| `Isolator::Ignorer.prepare(path:, regex_string:)` | `Isolator::Ignorer.prepare(path:)` with [structured YAML rules](README.md#yaml-rules) or a custom ignorer |

Check startup warnings for misspelled or removed adapter keys. Register custom adapters before loading the files.
An invalid field for a registered adapter raises `Isolator::Ignorer::ParseError` before any rules from that file take effect.

### Ruby predicates

Update `ignore_if` blocks that take arguments. Each block now receives one adapter instance.
Blocks that ignore their arguments still work.

```ruby
Isolator.adapters.http.ignore_if { |operation| operation.request.client == :webmock }
Isolator.adapters.active_job.ignore_if { |operation| operation.options[:queue] == :low }
```

For Active Job, `operation.job` holds a single job or an array of jobs for `ActiveJob.perform_all_later`.
Bulk enqueues now trigger the Active Job check. Rails 8.0 dispatches the full batch immediately, even for jobs
with `enqueue_after_transaction_commit = true`. On Rails versions that defer bulk jobs, only immediate jobs are checked inside the transaction.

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
