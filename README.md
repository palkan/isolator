[![Cult Of Martians](http://cultofmartians.com/assets/badges/badge.svg)](http://cultofmartians.com/tasks/isolator.html)
[![Gem Version](https://badge.fury.io/rb/isolator.svg)](https://badge.fury.io/rb/isolator)
![Build](https://github.com/palkan/isolator/workflows/Build/badge.svg)

# Isolator

Isolator helps detect unsafe operations in Ruby applications. It's primarily designed to catch non-atomic interactions within database transactions.

Examples:

```ruby
# HTTP calls within transaction
User.transaction do
  user = User.new(user_params)
  user.save!
  # HTTP API call
  PaymentsService.charge!(user)
end

#=> raises Isolator::HTTPError

# background job
User.transaction do
  user.update!(confirmed_at: Time.now)
  UserMailer.successful_confirmation(user).deliver_later
end

#=> raises Isolator::BackgroundJobError
```

Of course, Isolator can detect _implicit_ transactions too. Consider this pretty common bad practice–enqueueing background job from `after_create` callback:

```ruby
class Comment < ApplicationRecord
  # the good way is to use after_create_commit
  # (or not use callbacks at all)
  after_create :notify_author

  private

  def notify_author
    CommentMailer.comment_created(self).deliver_later
  end
end

Comment.create(text: "Mars is watching you!")
#=> raises Isolator::BackgroundJobError
```

Isolator also comes with a few optional plugins.

- **Cross-database transactions.** Set `config.disallow_per_thread_concurrent_transactions = true` to catch overlapping transactions on different connections in the same execution context.
- **Subtransactions.** Use `config.max_subtransactions_depth` to limit nesting. Set it to `0` to allow only the outer transaction.
- **[SSRF guard](#ssrf-guard).** Catch HTTP requests that bypass your filtering library, even outside a transaction.

Isolator uses [Traffic Inspector](#traffic-inspector) to intercept HTTP requests. It's bundled with the gem, and you can use it on its own, too.

Use transaction checks in development, test, and staging. We also recommend the [Rails runner sandbox in production](#protect-production-runner-commands) to prevent accidental side effects.

<br/>

<img src="https://cdn.evilmartians.com/badges/logo-no-label.svg" alt="Evil Martians logo" width="22" height="16" /> <b>Isolator</b> is built by <b><a href="https://evilmartians.com/">Evil Martians</a></b>, an American design and engineering consultancy for <b>developer tools, AI, and cybersecurity startups</b>.

## Agent skills

Isolator ships with a [skill for coding agents](skills/isolator/SKILL.md). It helps agents track down unsafe side effects, fix transaction violations, review HTTP clients, and troubleshoot blocked Rails runner commands.

With [Rails Hyperdrive](https://github.com/rails-hyperdrive/rails-hyperdrive), run `bin/rails hyperdrive:init` the first time or `bin/rails hyperdrive:sync` in an existing setup.

You can also install the skill from the bundled gem with the [skills CLI](https://skills.sh).

```sh
npx skills add "$(bundle show isolator)" --skill isolator
```

## Installation

Isolator requires Ruby 3.4 or later and supports Rails 8.0 or later.
If you use Ruby < 3.4 or Rails < 8.0, use Isolator 1.x.

Add Isolator after the gems you want it to check in your Gemfile. For development and test only, use the following setup.

```ruby
group :development, :test do
  gem "isolator"
end
```

To protect production runner commands too, use the [production setup](#protect-production-runner-commands) instead.

## Usage

`require "isolator"` detects loaded libraries and installs the corresponding [adapters](#adapters).
In Rails, Isolator also checks for HTTP clients loaded during application initialization.

For transaction violations, Isolator raises exceptions by default when `RAILS_ENV` or `RACK_ENV` is `test`.
It accounts for the outer transactions that [test frameworks](#transactional-tests-support) use to clean up data.
In other environments, [configure](#configuration) a logger or enable exceptions to see violations.
The [Rails runner sandbox](#rails-runner-sandbox) always raises when it blocks an operation.

### Selective loading

To choose which integrations to load, use `gem "isolator", require: false` in your Gemfile.
Load the libraries you want to check first. For example, to check only HTTP requests inside Active Record transactions, use the following setup.

```ruby
require "active_record"
require "isolator/core"
require "isolator/orm_adapters/active_record"
require "isolator/adapters/http"
```

`isolator/core` skips automatic adapter discovery, the Railtie, Database Cleaner integration, and the built-in transaction plugins.

### Configuration

In Rails, `config.isolator` exposes the same settings as `Isolator.configure`, including plugin settings.
Set them in `config/application.rb` or in an environment where Isolator is loaded.

```ruby
# config/environments/development.rb
Rails.application.configure do
  config.isolator.runner_sandbox = true # enabled by default
  config.isolator.backtrace_limit = 10
end
```

You can also configure Isolator directly in any Ruby application.

```ruby
Isolator.configure do |config|
  # Specify a custom logger to log offenses
  config.logger = nil

  # Raise exception on offense
  config.raise_exceptions = false # true in test env

  # Keep the first five frames in logs, reports, and exceptions. Use nil to keep all frames.
  config.backtrace_limit = 5

  # The ignorer loads YAML rules. A custom ignorer must implement .prepare(path:).
  config.ignorer = Isolator::Ignorer

  # Enable inline ignore comments with true or a list of directories.
  config.inline_ignores = false

  # Report overlapping transactions on separate connections
  config.disallow_per_thread_concurrent_transactions = false

  # Allow up to five nested transactions below the outer transaction
  config.max_subtransactions_depth = 5
end
```

#### Reporting violations

Set `config.report` to a callable that receives the exception with its filtered backtrace.
For example, to send violations to Rails' error reporter, add this to an initializer.

```ruby
Isolator.configure do |config|
  config.report = ->(exception) { Rails.error.report(exception) }
end
```

Reporting works independently of logging. If `raise_exceptions` is enabled, Isolator reports the exception before raising it.

#### Filtering backtraces

`config.backtrace_filter` receives the full backtrace as an array of `Thread::Backtrace::Location` objects.
Return the frames you want to keep. Isolator applies `backtrace_limit` after filtering.

For example, to show up to five frames from your Rails application's `app/` directory, keep the default limit and set this filter.

```ruby
Isolator.configure do |config|
  app_dir = "#{Rails.root}/app/"
  config.backtrace_filter = ->(frames) { frames.select { |frame| frame.path.start_with?(app_dir) } }
end
```

Use `frame.path`, `frame.lineno`, or `frame.base_label` to match a file, line, or method. Use `frame.to_s` for the formatted frame.

### Rails runner sandbox

When Isolator's Railtie is loaded, `bin/rails runner` and `bin/rails r` run in the sandbox by default.
It starts after application initialization and covers expressions, files, and stdin. It also applies to `rails query` on Rails versions that use the runner hook.

The sandbox blocks operations covered by enabled [adapters](#adapters), even outside a transaction or after commit.
This includes HTTP requests, job enqueues (including deferred jobs), mail delivery, and broadcasts.
It raises the adapter's exception even when `raise_exceptions` is false. Transaction [ignore rules](#ignore-offenses) and `Isolator.disable` do not bypass the sandbox.

**Database writes can persist.** The sandbox does not roll back changes or restrict file access, raw sockets, subprocesses, or unsupported clients.

Set `config.isolator.runner_sandbox = false` to disable the sandbox by default. To override the default for one command, use `ISOLATOR_SANDBOX`.

```sh
ISOLATOR_SANDBOX=off bin/rails runner script.rb
ISOLATOR_SANDBOX=on bin/rails runner script.rb
```

If you turn off a sandbox enabled by default, Isolator warns on stderr before the script runs. Normal transaction checks still apply.
Values other than `on` and `off` stop the command before the script runs. Use `Isolator.sandbox?` to check the current mode.

#### Protect production runner commands

We recommend keeping the sandbox on by default in production. Even a script that only reads data can trigger an HTTP request or enqueue a job.
Review scheduled runner scripts that intentionally send requests, enqueue jobs, or deliver mail before enabling it.

Replace the grouped Gemfile entry above with a single entry available in all environments.

```ruby
# Gemfile
gem "isolator", require: false
```

Load the full gem outside production. In production, load the core and Railtie during boot to register the sandbox without tracking database transactions.
Rails runs Railtie hooks before the application's `runner` block. If you first require `isolator` inside that block, the sandbox stays off and Rails skips the `ISOLATOR_SANDBOX` override.

```ruby
# config/application.rb, after Bundler.require(*Rails.groups)
if Rails.env.production?
  require "isolator/core"
  require "isolator/railtie"
else
  require "isolator"
end
```

In the existing production configuration block, load the adapters only for commands that use the runner hook. This keeps them out of web and worker processes.

```ruby
# config/environments/production.rb
Rails.application.configure do
  config.isolator.runner_sandbox = true

  runner do
    require "isolator/adapters"
  end
end
```

To allow a particular operation in **all production runner commands**, disable its adapter inside the same `runner` block, after loading the adapters.
For example, a maintenance script might broadcast progress updates through Action Cable. This lets all runner scripts broadcast to any channel while keeping HTTP, job, and mail checks active.

```ruby
runner do
  require "isolator/adapters"

  ActiveSupport.on_load(:action_cable) do
    Isolator.adapters.action_cable.disable!
  end
end
```

Verify the setup without sending a request. The command should print `true` followed by each adapter ID and its enabled state.

```sh
bin/rails runner -e production 'p Isolator.sandbox?, Isolator.adapters.transform_values(&:enabled?)'
```

**Database writes can still persist.** This setup skips transaction checks in production, so opting out with `ISOLATOR_SANDBOX=off` leaves the command without either check.

### Callbacks

Use these callbacks to track transactions or build custom extensions.

```ruby
# This callback is called when Isolator enters the "danger zone"—a within-transaction context
Isolator.before_isolate do
  puts "Entering a database transaction. Be careful!"
end

# This callback is called when Isolator leaves the "danger zone"
Isolator.after_isolate do
  puts "Leaving a database transaction. Everything is fine. Feel free to call slow HTTP APIs"
end

# This callback is called every time a new transaction is open (root or nested)
Isolator.on_transaction_begin do |event|
  puts "New transaction from #{event[:connection_id]}. " \
       "Current depth: #{event[:depth]}"
end

# This callback is called every time a transaction is completed
Isolator.on_transaction_end do |event|
  puts "Transaction completed from #{event[:connection_id]}. " \
       "Current depth: #{event[:depth]}"
end
```

### Ractor support

On Ruby 4+, configure standalone Isolator once in the main Ractor before starting workers. Each worker uses the same configuration and tracks its own transactions. No worker setup is required.

Custom configuration values and callbacks must be shareable across Ractors. Use `Ractor.shareable_lambda` or `Ractor.shareable_proc` for callbacks.

```ruby
Isolator.configure do |config|
  config.report = Ractor.shareable_lambda { |error| warn(error.message) }
end
```

### Transactional tests support

 - Rails' baked-in [use_transactional_tests](https://api.rubyonrails.org/classes/ActiveRecord/FixtureSet.html#class-ActiveRecord::FixtureSet-label-Transactional+Tests)
 - [database_cleaner](https://github.com/DatabaseCleaner/database_cleaner) gem. Make sure that you require isolator _after_ database_cleaner.

### Supported ORMs

- `ActiveRecord` >= 8.0
- `ROM::SQL` (only if Active Support instrumentation extension is loaded). Make sure that you load the extension (`ROM::SQL.load_extensions(:active_support_notifications)`) _before_ requiring isolator.

### Adapters

Each adapter checks an operation before the underlying library runs it.

| Adapter | Operation |
| --- | --- |
| [`:http`](#traffic-inspector) | HTTP requests, including WebMock stubs and VCR replays |
| [`:ssrf`](#ssrf-guard) | HTTP requests that bypass SSRF filtering (opt-in) |
| `:active_job` | `ActiveJob::Base#enqueue` and `ActiveJob.perform_all_later` |
| `:sidekiq` | `Sidekiq::Client#raw_push`, including bulk pushes |
| `:resque` | `Resque.enqueue` |
| `:resque_scheduler` | `Resque.enqueue_at` |
| `:sucker_punch` | `SuckerPunch::Queue.find_or_create` |
| `:mailer` | `Mail::Message#deliver` |
| `:action_cable` | `ActionCable::Server::Base#broadcast` |

Use the adapter ID to check availability or temporarily disable a check.

```ruby
Isolator.has_adapter?(:http) # => true
Isolator.adapters.http.disable!
Isolator.adapters.http.enable!
```

For a single job, Isolator skips the check when the job class sets `enqueue_after_transaction_commit = true`.
For a bulk enqueue, Isolator checks the jobs that Rails dispatches immediately. Rails 8.0 dispatches the entire batch immediately.
Rails 8.1 and later can defer individual jobs until commit.

Isolator checks jobs before they reach the queue backend. If your backend already handles transactions, you can disable this check with `Isolator.adapters.active_job.disable!` after loading `active_job/base`.

See [Custom Adapters](#custom-adapters) to check other operations.

#### Traffic Inspector

Isolator bundles and automatically activates Traffic Inspector.

Traffic Inspector supports Net::HTTP, HTTPClient, HTTP.rb, HTTPX, Excon, Ethon (including Typhoeus), Async::HTTP, and NetHttp2.
It also inspects WebMock stubs and VCR replays. Clients such as Faraday work through their underlying HTTP adapter.

To use Traffic Inspector on its own, add `gem "isolator", require: false` to your Gemfile and load your HTTP clients first.

```ruby
require "traffic_inspector"

TrafficInspector.before_request do |request|
  p request.to_h
  #=> {method: "GET", scheme: "https", host: "example.com", port: 443,
  #    path: "/posts", client: :net_http, query: "page=2"}
end

TrafficInspector.after_request do |request, outcome|
  p outcome.to_h
  #=> {status: 200, exception_class: nil, duration: 0.042, dispatched: true, retry_count: 0}
end
```

`duration` is in seconds. `retry_count` excludes the first attempt and is `nil` when unavailable.

To defer activation, use `require "traffic_inspector/core"` and call `TrafficInspector.activate` when ready.
Call it again after loading additional clients. It returns the IDs of newly activated adapters.
Use `TrafficInspector.active_adapters` to list all installed HTTP adapters.

#### SSRF guard

Suppose your app lets users specify a webhook URL. You use [ssrf_filter](https://github.com/arkadiyt/ssrf_filter) to prevent server-side request forgery (SSRF). How do you make sure nobody accidentally uses `Net::HTTP.post` directly?

Load the SSRF guard after your HTTP clients and filtering library in development, test, or staging.

```ruby
require "ssrf_filter"
require "isolator/ssrf"

# In test, even if the request is stubbed with WebMock
Net::HTTP.post(URI(webhook_url), payload)
#=> raises Isolator::UnfilteredRequestError

SsrfFilter.post(webhook_url, body: payload, max_redirects: 0)
```

The guard checks whether a request went through a filtering helper. Your application is still responsible for validating the destination.
If you use your own client, wrap only the call that sends the request to the validated destination.

```ruby
Isolator::SSRF.filtered { http.request(request) }
```

Every request inside the block counts as filtered, including nested calls. Transaction checks and the runner sandbox still apply.

For a fixed API origin, you can add an [ignore rule](#yaml-rules) to `.isolator_ignore.yml`.

```yaml
ssrf:
  - origin: https://api.stripe.com
```

This skips only the SSRF check for that exact origin (scheme, host, and port). The rule applies to every caller. Restrict it to a `file` and optionally a `caller` if your app also accepts user-supplied URLs for that origin.

### Fix Offenses

For the actions that should be executed only after successful transaction commit (which is mostly always so), you can try to use the `after_commit` callback from [after_commit_everywhere] gem (or use native AR callback in models if it's applicable).

### Ignore offenses

An ignore rule suppresses a violation for one [adapter](#adapters). The operation still runs.
Isolator stops at the first matching rule. Other adapters, including the queue backend, still run their own checks.

#### YAML rules

Rails loads two files from the project root after initialization. Use `.isolator_todo.yml` for violations you plan to fix
and `.isolator_ignore.yml` for intentional exceptions. Both files use the same format.

```yaml
sidekiq:
  - app/models/user.rb:20
  - app/models/sales/**/*.rb

active_job:
  - job: ActiveStorage::AnalyzeJob
    file: app/services/image_import.rb

http:
  - method: POST
    host: api.example.org
    path: /events
  - file: app/services/publisher.rb
    caller: publish
    host: metrics.example.org
  - client: webmock
    host: billing.example.org
```

All fields in one entry must match. Each entry is an alternative.
For example, the second HTTP rule ignores requests to `metrics.example.org` from `publish` in `app/services/publisher.rb`.
The third rule ignores WebMock stubs for `billing.example.org`. A real request to the same URL still triggers a check.

- **All adapters** accept a file path or glob, optionally followed by `:line`. Relative paths start at the working directory.
  In a mapping, use `file` with an optional `line` or `caller`. These fields must match the same stack frame.
  `caller` matches the method's definition name, including inside a block or when called through an alias.
- **Active Job** matches `job` against the exact class name. For a batch, every job being checked must match the rule.
- **HTTP** matches `method` and `host` case-insensitively. The host must match in full. The `path` must match exactly and excludes the query string.
  Use `client` to match one exact [Traffic Inspector](#traffic-inspector) adapter ID.

The client ID appears in the violation details, for example `[net_http] POST api.example.org:443/events`.
It identifies the adapter that intercepted the request. Faraday using Net::HTTP reports `net_http`.
A VCR replay intercepted by WebMock reports `webmock`. A replay intercepted directly by VCR reports `vcr`.

Use YAML aliases to share a list of rules across adapters.

```yaml
http: &shared_paths
  - app/models/user.rb:20

active_job: *shared_paths
```

Isolator prints a warning to standard error for unknown adapter keys and loads the valid rules.
It skips unavailable built-in adapters without a warning. Invalid fields for a registered adapter raise `Isolator::Ignorer::ParseError`.

Outside Rails, register your adapters first, then load each file with `Isolator::Ignorer.prepare(path: ".isolator_ignore.yml")`.

#### Inline ignores

Use a Ruby comment to ignore one [adapter](#adapters) at a specific call site.
Add `gem "require-hooks", require: false` to your Gemfile and enable inline ignores before loading the files you want to check.
If [require-hooks](https://github.com/ruby-next/require-hooks) is unavailable, Isolator warns and leaves inline ignores off.

```ruby
Isolator.configure do |config|
  config.inline_ignores = true
end
```

`true` watches Ruby files under `app/` and `lib/`. To replace that list, set `config.inline_ignores = %w[app lib extras]`.

```ruby
Metrics.increment("published") # isolator:disable http -- Counts attempts even on rollback

# isolator:disable-next-line active_job
AuditJob.perform_later(
  user.id,
  "publish_attempt"
)
```

Put `isolator:disable` at the end of the call line or `isolator:disable-next-line` directly above it.
For a multiline call, target the line where the call starts. Append an optional reason after `--`.

Each comment creates a [file and line rule](#yaml-rules) for the named adapter.
It applies to every matching operation with that line in its call stack, including calls made inside a helper.
Isolator reads comments when Ruby loads the file. Reloading the file replaces its inline rules and leaves YAML rules intact.

#### Ruby predicates

Use `ignore_if` for conditions that depend on runtime data. The block receives an adapter instance describing the operation.
Return a truthy value to ignore it.

```ruby
Isolator.adapters.active_job.ignore_if do |operation|
  operation.options[:queue] == :low
end

Isolator.adapters.http.ignore_if do |operation|
  operation.request.client == :webmock && operation.request.host == "api.example.org"
end

Isolator.adapters.sidekiq.ignore_if { Thread.current[:sidekiq_postpone] }
```

### Using with Sidekiq in tests

Load Sidekiq and configure its test mode before loading Isolator. For example, with Sidekiq 8.1, use the following setup in your test helper.

```ruby
require "sidekiq"
Sidekiq.testing!(:fake)
require "isolator"
```

## Custom Adapters

To add a custom adapter, subclass `Isolator::Adapter` and register the class with `Isolator.register_adapter`.

Suppose `PaymentGateway#charge` sends a payment to an external service. The adapter below checks the call before the gateway sends the payment.

```ruby
class PaymentAdapter < Isolator::Adapter
  module Extension
    def charge(invoice, ...)
      PaymentAdapter.check(invoice)
      super
    end
  end

  def self.install
    PaymentGateway.prepend(Extension)
  end

  def initialize(invoice)
    @invoice = invoice
  end

  def details
    "Invoice ##{@invoice.id}"
  end
end

Isolator.register_adapter(:payment, PaymentAdapter)
```

- `.install` attaches the wrapper. For a class method, prepend the extension to `PaymentGateway.singleton_class`.
- `.check` creates an adapter instance when the check is active, then evaluates the ignore rules against it. Pass it the values your adapter needs. `super` forwards the original arguments and block to the gateway.
- `#details` supplies optional context for the error. Omit sensitive data. Override `#exception_class` to use a subclass of `Isolator::UnsafeOperationError`.

Registration calls `.install!`, which runs `.install` once per adapter class. Each ID must be unique.
Use `Isolator.adapters.payment.disable!` to stop checking calls and `enable!` to resume.

### Reloading application classes in Rails

If Rails reloads `PaymentGateway`, keep `PaymentAdapter` in a file that Rails loads only once.
Replace the registration line above with this initializer code.

```ruby
Isolator.register_adapter(:payment, PaymentAdapter, install: false)

Rails.application.config.to_prepare do
  PaymentAdapter.install
end
```

Each time Rails replaces the gateway class, `.install` attaches the extension to the new class.
The adapter stays registered across reloads.

## Troubleshooting

### Verbose output

Set `ISOLATOR_DEBUG=true` or `Isolator.debug_enabled = true` to trace transaction activity.
In Rails, debug output shows the first frame that passes the Rails backtrace cleaner.
Set `ISOLATOR_BACKTRACE_LENGTH` to change the number of debug frames, or set it to `0` to hide them.
This setting is independent of `config.backtrace_limit`.

## ActionMailer jobs

`ActionMailer::MailDeliveryJob` inherits directly from `ActiveJob::Base`. Setting `enqueue_after_transaction_commit` on `ApplicationJob` has no effect on mail delivery jobs.

To defer mail delivery jobs until the transaction commits, set `ActionMailer::MailDeliveryJob.enqueue_after_transaction_commit = true`. To apply the same default to all jobs, set it on `ActiveJob::Base`.

See https://github.com/palkan/isolator/issues/93 for details.

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/palkan/isolator.

## License

The gem is available as open source under the terms of the [MIT License](http://opensource.org/licenses/MIT).

[after_commit_everywhere]: https://github.com/Envek/after_commit_everywhere
