# Background jobs and mail

Identify the enqueue API, the concrete job class and its queue backend. Inspect both the Active Job and backend adapters. An exemption on one leaves the other active.

## Single enqueue

For a Rails job that should always wait for commit, set the policy on the narrowest applicable class.

```ruby
class ReceiptJob < ApplicationJob
  self.enqueue_after_transaction_commit = true
end
```

Keep the existing `perform` implementation. Verify that Active Record's deferral integration is installed and the backend receives the job at the intended time. Isolator skips its ordinary single-job transaction check for this setting. The runner sandbox still blocks the attempt.

If only one call site should defer, use a [transaction callback](transactions.md). Pass IDs or a deliberate snapshot of values. Check what happens when a record changes or disappears before execution.

## Special cases

- `ActiveJob.perform_all_later` bypasses individual enqueue callbacks. Rails 8.0 dispatches bulk jobs immediately. On Rails versions with bulk deferral, a mixed batch can send immediate jobs now and deferred jobs on commit. Isolator checks the immediate subset for transaction violations. For portability, defer the whole batch explicitly if all jobs must wait.
- `deliver_later` normally uses `ActionMailer::MailDeliveryJob`, which inherits from `ActiveJob::Base`. A setting on `ApplicationJob` does not reach it. Check the mailer's configured delivery job. Scope the change to that class or call site.
- `deliver_now`, direct Sidekiq or Resque pushes, and direct HTTP calls bypass Active Job deferral. Trace the actual dispatch.
- If a backend buffers writes transactionally, prove visibility and rollback behavior before considering an [exemption](ignores.md).

## Test at the queue boundary

Use a recording queue adapter. Assert the queue is empty inside a real transaction, contains the expected job once after commit, and stays empty after rollback. Also test an enqueue outside a transaction. For mixed batches, compare class names and counts at each point. An assertion that `perform_later` was called cannot prove when the job reached the backend.
