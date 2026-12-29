---
name: isolator
description: Set up Isolator and diagnose unsafe side effects in Ruby and Rails apps. In apps using Isolator, use when adding or reviewing HTTP calls, webhooks, jobs, mail or broadcasts around transactions and callbacks, checking SSRF filtering, running Rails scripts, or investigating missing checks and Isolator errors.
---

# Isolator

A database rollback cannot recall an email, an HTTP request or a job that a worker has already picked up. Before changing an operation, determine what should happen if the caller rolls back, retries, or crashes just after commit.

This skill covers Isolator 2. Check the app's lockfile and any path or Git override. For a development checkout, verify the APIs in the bundled source. For 1.x, use the installed version's documentation.

## Pick the relevant check

| What happened | What to inspect |
| --- | --- |
| An operation runs inside a transaction | Find the outer transaction, including implicit saves and callbacks. Decide when the effect should become visible. |
| The error says the runner sandbox blocked an operation | Check the command's purpose. Moving the call after commit will still trigger the sandbox. |
| `Isolator::UnfilteredRequestError` | Trace how the client validates the destination and sends the request. This check can run outside transactions. |

One request can trigger several checks. The first exception can stop later checks. After fixing it, exercise the path again.

## Read only what the task needs

| Task | Reference |
| --- | --- |
| Install, inspect adapters, debug a silent check or collect JSON diagnostics | [Setup and troubleshooting](references/setup.md) |
| Fix model callbacks, nested transactions, cross-database work or delivery guarantees | [Transactions](references/transactions.md) |
| Enqueue a job, a batch or mail after commit | [Background jobs](references/background-jobs.md) |
| Inspect data or troubleshoot a blocked script | [Rails runner](references/runner.md) |
| Review outbound HTTP, webhook filtering, stubs or replays | [HTTP and SSRF](references/http-and-ssrf.md) |
| Explain an existing exemption or add a narrow one | [Ignore rules](references/ignores.md) |
| Cover missing I/O, wrap Curb or define a custom check | [Custom adapters](references/custom-adapters.md) |

## Verify the change

- Reproduce the relevant path with a test queue, stub or local receiver. Confirm the check can fire before relying on a passing test.
- Count actual effects. For work tied to a commit, demonstrate one dispatch on success and none on rollback. For an exemption, test a nearby operation that must still fail.
- During review, look for broad rescues, retries through unchecked clients, wider ignores, disabled adapters and work moved to another thread. Check whether the change preserves the intended behavior on failure.
- Report the trigger, the change, what you observed and any paths that remain unverified. Keep credentials and private payloads out of reports.
