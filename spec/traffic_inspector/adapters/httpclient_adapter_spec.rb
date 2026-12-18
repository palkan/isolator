# frozen_string_literal: true

require "spec_helper"

describe HTTPClient do
  let(:client) { HTTPClient.new }
  let(:headers) { {"accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3", "accept" => "*/*", "user-agent" => "Ruby", "host" => "127.0.0.1:#{FakeWeb.port}"} }
  let(:get_request) { client.get_content(URI("#{FakeWeb.url}/?lang=ruby&author=matz"), {}, headers) }

  def get_request_dynamic_params
    uri = URI("#{FakeWeb.url}/?lang=ruby")
    query = {author: "matz"}
    client.get(uri, query, headers)
  end

  def post_request
    uri = URI("#{FakeWeb.url}/data?lang=ruby")
    client.post(uri, "author" => "Matz")
  end

  def post_json
    uri = URI("#{FakeWeb.url}/json")
    JSONClient.new.post(uri, "lang" => "Ruby", "author" => "Matz")
  end

  it_behaves_like "an inspected HTTP client", "httpclient"
end
