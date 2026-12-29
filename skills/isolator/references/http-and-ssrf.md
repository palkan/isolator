# HTTP and SSRF

## Locate the actual request

Trace the wrapper to its transport. For example, Faraday may dispatch through Net::HTTP or Excon. Inspect `TrafficInspector.active_adapters`. If needed, temporarily observe the request in a test with synthetic data.

```ruby
subscription = TrafficInspector.before_request do |request|
  warn [request.client, request.method, request.host].inspect
end
begin
  exercise_client
ensure
  subscription.unsubscribe
end
```

Replace `exercise_client` with the failing call. An earlier subscriber can raise before this one runs. Use `after_request` with `|request, outcome|` to inspect `status`, `exception_class`, `dispatched` and `retry_count`. Dispatch can mean a stub or replay. A client can also retry internally. Count actual requests at a local receiver.

WebMock stubs and VCR replays are checked. A replay through WebMock can report `webmock`, while direct VCR interception reports `vcr`. A passing stub cannot establish what address the real client connected to. See [custom adapters](custom-adapters.md) for an unsupported transport.

## Diagnose the filtering check

In development, test or staging, load the app's filtering library and HTTP clients before opting in.

```ruby
require "ssrf_filter"
require "isolator/ssrf"
```

The first line applies to apps using that gem. The guard also works with custom clients. Load it before Rails reads ignore files. Confirm `Isolator.has_adapter?(:ssrf)` and check its enabled state. The `ssrf` adapter can report a raw request to a public host outside a transaction. It checks use of filtering helpers. It cannot tell who supplied the URL or prevent every network connection. Net::HTTP may already have opened a socket.

For a fixed API owned by the app's configuration, consider an exact `ssrf` [origin rule](ignores.md). For a user-supplied destination, put the defense in the application so it works with Isolator absent.

- With [ssrf_filter](https://github.com/arkadiyt/ssrf_filter), use the actual filtered dispatch, for example `SsrfFilter.post(url, body: payload, max_redirects: 0)` when redirects are unnecessary. The integration marks the gem's HTTP verbs automatically. Keep unrelated I/O out of response blocks.
- With [Surfguard](https://github.com/basecamp/surfguard#pinning-with-nethttp), use its pinned connection recipe. Reject disallowed schemes, credentials and the app's own destinations. Resolve at dispatch, handle rejection and use a vetted address for the connection. Preserve the original hostname for TLS and HTTP. A preflight followed by a fresh DNS lookup leaves a gap.
- For a reviewed custom client, wrap only the validated send. Keep production code independent of a development-only dependency.

```ruby
def send_checked_request(http, request)
  return http.request(request) unless defined?(Isolator::SSRF)

  Isolator::SSRF.filtered { http.request(request) }
end
```

Here `http` must already be configured to use the approved destination. Every nested request in the block is marked filtered. This marker does no validation. The transaction and runner checks still apply. Review each redirect and retry, including client-managed hops that may be invisible to TrafficInspector.

## Review failure paths

Keep rescues specific to the expected transport or validation error. Check broad rescues in wrappers, retry handlers and jobs. They can swallow `Isolator::UnfilteredRequestError` or fall back to an unfiltered request. A successful test or exit status alone can hide a blocked attempt.

Use controlled fixtures and a stub resolver. Exercise an approved destination, a refused address, a self-call and a redirect to a refused destination. Assert that no fallback sends a request. Verify the application still rejects unsafe destinations with the guard absent. Never probe real internal services.
