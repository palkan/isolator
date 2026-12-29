# Ignore rules

First identify which adapter objected and why the operation is intentional. If the operation must wait for commit, fix [its timing](transactions.md). If a URL can come from a user, review [the client](http-and-ssrf.md). An ignore lets the operation proceed past one check.

## Find or narrow a rule

Rails loads `.isolator_todo.yml` for existing debt and `.isolator_ignore.yml` for intentional exceptions after initialization. Outside Rails, register adapters first and use `Isolator::Ignorer.prepare(path: ".isolator_ignore.yml")`.

```yaml
http:
  - file: app/services/metrics.rb
    caller: record_attempt
    method: POST
    origin: https://metrics.example.org
    path: /events
ssrf:
  - file: app/services/billing_client.rb
    origin: https://api.stripe.com
active_job:
  - file: app/services/import.rb
    job: AuditAttemptJob
```

Each list item is an alternative. All fields in one item must match.

- A file path, glob or `file:line` shorthand can match any frame. In a mapping, `caller` and `line` require `file` and must match the same frame. Use the defined method name for `caller`. Check helpers higher in the stack.
- For `http` and `ssrf`, `origin` compares scheme, case-insensitive host and effective port. Omit paths, trailing slashes, credentials, queries and fragments. Bare `host` also permits other schemes and ports. `path` excludes the query. `client` identifies the intercepting adapter.
- For `active_job`, the exact job class must match every job being checked in a batch. A backend such as Sidekiq has its own check.

## Inline or runtime exceptions

For a single line, check that the optional `require-hooks` gem is present and `config.inline_ignores` was enabled before the file loaded. The default roots when enabled are `app` and `lib`. A list of paths replaces them.

```ruby
Metrics.increment("attempt") # isolator:disable http -- Count attempts even on rollback
# isolator:disable-next-line http -- Count attempts even on rollback
Metrics.increment("another_attempt")
```

Target the line where a multiline call starts. Each comment becomes a file and line rule and can cover nested calls. Reload the file after editing. For runtime-only criteria, use the registered adapter's `ignore_if` with an operation object, for example `Isolator.adapters.active_job.ignore_if { |op| op.options[:queue] == :audit }`. Check the breadth of the predicate before adopting it.

Test the allowed call and a close counterexample, such as a different origin or caller. Confirm `http` and `ssrf` exemptions remain independent. The runner sandbox still blocks covered operations.
