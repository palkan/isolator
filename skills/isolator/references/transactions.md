# Transactions and delivery

## Locate the outer boundary

Trace from the actual dispatch back to the caller. A save, destroy, touch or association change may open a transaction. An `after_create` or `after_save` callback runs before commit. Inspect callers of the service too. Moving a request below an inner block can leave it inside the caller's transaction.

Use the narrowest callback whose lifetime matches the work.

- For a model lifecycle event, use a scoped callback such as `after_create_commit`. Check whether several saves in one transaction should produce one event or several.
- When the service owns a transaction, register work on the yielded transaction. Capture stable values if the object could change before commit.
- For code called with or without transactions, use `ActiveRecord.after_all_transactions_commit`. It runs immediately when no relevant transaction is open. If the app already uses `after_commit_everywhere`, follow its existing conventions.

```ruby
Order.transaction do |transaction|
  order.update!(state: "paid")
  order_id = order.id
  transaction.after_commit { ReceiptJob.perform_later(order_id) }
end
```

If only enqueue timing matters, consider [Active Job deferral](background-jobs.md). A remote response required to decide whether to commit needs a different design. Clarify consistency and compensation requirements before moving that call.

## Nested and concurrent work

A nested transaction usually joins its parent. `requires_new: true` can create a savepoint. Releasing a savepoint still allows the outer transaction to roll back. Verify that rolling back the inner scope drops its work even when the outer scope commits.

`max_subtransactions_depth` counts levels below the root. A value of zero flags the first nested level that Isolator tracks. `disallow_per_thread_concurrent_transactions` flags overlapping transactions on different connections in the current execution context. Check database roles, shards and model base classes. Waiting for multiple commits cannot undo a write that already committed on one database.

## Prove the result

Use a queue spy or receiver. Observe no dispatch before commit, one after successful commit, and none after rollback. Include an outer rollback around the updated service. Materialize lazy transactions with a query or write. If fixture transactions mask commit behavior, isolate a real-commit test and clean up its data. Avoid changing global thresholds to make it pass.

A callback failure happens after the database write is durable. A crash between commit and dispatch can lose work. If delivery must survive crashes, consider an outbox row written in the same transaction, a retrying dispatcher and an idempotent consumer. Check existing retry and deduplication behavior before changing guarantees.
