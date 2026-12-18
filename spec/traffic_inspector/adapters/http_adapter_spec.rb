# frozen_string_literal: true

require "spec_helper"

return unless defined?(HTTP::Client)

describe HTTP do
  let(:headers) { {"accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3", "accept" => "*/*", "user-agent" => "Ruby", "host" => "127.0.0.1:#{FakeWeb.port}"} }
  let(:get_request) { HTTP.get("#{FakeWeb.url}/?lang=ruby&author=matz", headers: headers) }
  let(:get_request_dynamic_params) { HTTP.get("#{FakeWeb.url}/?lang=ruby", headers: headers, params: {author: "matz"}) }
  let(:post_request) { HTTP.post("#{FakeWeb.url}/data?lang=ruby", body: "author=Matz") }
  let(:post_json) do
    HTTP.post("#{FakeWeb.url}/json",
      body: JSON.generate({"lang" => "Ruby", "author" => "Matz"}),
      headers: {"Content-Type" => "application/json; charset=utf-8"})
  end

  it_behaves_like "an inspected HTTP client", "http"
end
