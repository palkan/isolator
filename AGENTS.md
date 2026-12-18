# Isolator Development Guidelines

## Project overview

Isolator is a Ruby gem that detects non-atomic operations (e.g., HTTP requests, background job scheduling) within database transactions.

### Architecture

- ORM adapters (`lib/isolator/orm_adapters/`) track database transaction lifecycles.
- `Isolator::TransactionManager` tracks open transactions and isolation thresholds per connection and execution context.
- Adapters (`lib/isolator/adapters/`) intercept potentially unsafe operations and notify Isolator when they occur within a transaction. Use `Isolator.isolate` to register an adapter.
- Plugins (`lib/isolator/plugins/`) use lifecycle callbacks to implement additional checks, such as limiting the depth of nested transactions.

### Dependencies and adapter activation

- Keep runtime dependencies minimal. Add gems required only to test integrations as development dependencies in `isolator.gemspec`.
- Most integrations are optional. Isolator must work when the corresponding gems are absent.
- Isolator detects available integrations at load time using `defined?` checks and ActiveSupport load hooks. Load order matters.
- In Rails, the Railtie loads adapters again after application initialization to detect dependencies loaded during boot.
- When adding an adapter, follow the existing activation patterns. Do not explicitly require an optional dependency to activate its adapter.

## Testing guidelines

### Running specs

- Run the full suite with `bundle exec rspec`. Pass a file path or line number to run specific examples.
- The root Gemfile loads `Gemfile.local` by default. Use `LOCAL_GEMFILE` to select another local dependency configuration, e.g., `LOCAL_GEMFILE=Gemfile.local.rails70 bundle exec rspec`.

### Writing specs

- Use `describe` instead of `RSpec.describe`. Use `specify` for examples that need no description.
- Prefer testing observable behavior through public APIs.
- For adapters, test both unsafe operations inside transactions and safe operations outside transactions.
- Use `spec/integrations/` for scenarios that require a separate Ruby process (e.g., gem loading order or test framework integration). Use the existing `run_rspec` and `run_minitest` helpers.
- Prefer feature detection over explicit version checks when possible.
- For regression tests, verify that the test fails before applying the fix.

## Review guidelines

Before reporting a feature or fix as done:

1. Run `bundle exec rake` to perform all checks.
2. Check backward compatibility with supported Ruby and Rails versions.
3. Check for unintended runtime dependencies and changes to adapter activation or load order.
4. Report what you changed, what you checked, and what you did not check.

## Docs style

- ASD-STE100 Simplified Technical English + NN/g readability.
- Keep temporary and personal documents in `*.local.md` files (git-ignored). Use another location only when the user tells you to.
- Never modify user-facing documentation (including `README.md` and `CHANGELOG.md`) unless explicitly instructed by the user. Always propose the changes and obtain approval before writing them.
