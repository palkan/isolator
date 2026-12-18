# frozen_string_literal: true

require "spec_helper"

return unless defined?(Curl::Easy)

describe Curl do
  let(:headers) { {"accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3", "accept" => "*/*", "user-agent" => "Ruby", "host" => "127.0.0.1:#{FakeWeb.port}"} }
  let(:get_request) do
    Curl::Easy.http_get("#{FakeWeb.url}/?lang=ruby&author=matz") do |http|
      headers.each { |(k, v)| http.headers[k] = v }
    end
  end

  let(:post_request) { Curl::Easy.http_post("#{FakeWeb.url}/data?lang=ruby", "author=Matz") }
  let(:post_json) do
    Curl::Easy.http_post("#{FakeWeb.url}/json", JSON.generate({"lang" => "Ruby", "author" => "Matz"})) do |curl|
      curl.headers["Content-Type"] = "application/json; charset=UTF-8"
    end
  end

  it_behaves_like "an inspected HTTP client", "curb"
end
