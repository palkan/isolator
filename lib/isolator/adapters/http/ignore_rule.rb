# frozen_string_literal: true

require "uri"

class Isolator::Adapters::HTTPIgnoreRule < Isolator::Adapter::IgnoreRule
  def initialize(method: nil, host: nil, path: nil, client: nil, origin: nil, **location)
    super(**location)
    @method = method&.upcase
    @host = host
    @path = path
    @client = client&.to_sym
    @origin = parse_origin(origin) if origin
  end

  def match?(operation)
    request = operation.request
    return false if @client && @client != request.client
    return false if @method && @method != request.method
    return false if @host && !@host.casecmp?(request.host)
    return false if @path && @path != request.path
    return false if @origin && !matches_origin?(request)

    super
  end

  private

  def matches_origin?(request)
    scheme, hostname, port = @origin
    scheme == request.scheme && port == request.port &&
      hostname.casecmp?(request.host.delete_prefix("[").delete_suffix("]"))
  end

  def parse_origin(value)
    uri = URI.parse(value)
    if uri.is_a?(URI::HTTP) && !uri.host.to_s.empty? && !uri.userinfo && uri.path.empty? &&
        !uri.query && !uri.fragment && uri.port.between?(1, 65_535) && !value.end_with?(":") && !uri.host.include?("*")
      return [uri.scheme, uri.hostname, uri.port]
    end

    raise ArgumentError, "expected an HTTP or HTTPS origin"
  rescue URI::Error
    raise ArgumentError, "invalid origin"
  end
end
