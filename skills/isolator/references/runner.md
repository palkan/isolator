# Rails runner

Use the app's normal `bin/rails runner` or `bin/rails r` for authorized scripts. Prefer a narrow query, a limited result and only the fields needed. **Database writes can persist**, including writes made before a later operation raises. There is no automatic rollback.

## Check the actual command

Confirm the target environment, bundle and application boot code. In an app with Isolator loaded, inspect the same environment you intend to use.

```sh
bin/rails runner 'p Isolator.sandbox?, Isolator.adapters.transform_values(&:enabled?)'
```

The Railtie enables the sandbox by default for expressions, files and stdin. It also applies to versions of `rails query` that use the runner hook. Initializers run before it starts. Scripts launched with plain Ruby, console sessions and child processes need separate verification.

- Enabled adapters block covered HTTP requests, enqueues including deferred jobs, mail and broadcasts. Check the specific adapter. Files, raw sockets, subprocesses, missing clients and disabled adapters remain outside coverage.
- The sandbox applies across threads and fibers. Transaction ignores, `Isolator.disable` and `raise_exceptions = false` cannot bypass it. A rescued violation can still produce a successful exit.
- `ISOLATOR_SANDBOX=on` requests protection from a loaded Railtie. Verify the mode and adapters before relying on it. `off` can allow real effects. If the app default is on, Isolator warns on stderr before running the script. The hook consumes the override.

If a read triggers a blocked operation, identify the callback or client. Try a narrower query such as `pluck` that avoids model initialization when appropriate. If the task requires the blocked effect, explain it and confirm authorization before retrying. Avoid changing the application default to run a single script.

## Keep output usable

For JSON output, capture the streams separately and check status before parsing. Inspect stderr for warnings even on success. Do not merge streams or enable stdout debug tracing during this run.

```ruby
require "json"
require "open3"

out, err, status = Open3.capture3("bin/rails", "runner", "puts JSON.generate(User.count)")
warn err unless err.empty?
raise "runner failed" unless status.success?
count = JSON.parse(out)
```

## Production setup

If the app needs only runner protection in production, make the gem available with `require: false`. Require `isolator/core` and `isolator/railtie` during production boot after Rails loads. In the application's `runner` block, require `isolator/adapters`. Loading the Railtie for the first time inside that block misses its hook. Verify normal web boot and runner boot separately. This setup omits transaction tracking in production.
