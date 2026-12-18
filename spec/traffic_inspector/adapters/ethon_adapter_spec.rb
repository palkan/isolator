# frozen_string_literal: true

require "spec_helper"

describe Ethon do
  let(:headers) { {"accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3", "accept" => "*/*", "user-agent" => "Ruby", "host" => "127.0.0.1:#{FakeWeb.port}"} }
  let(:get_request) do
    easy = Ethon::Easy.new
    easy.http_request("127.0.0.1:#{FakeWeb.port}/?lang=ruby&author=matz", :get, headers: headers)
    easy.perform
  end

  let(:get_request_dynamic_params) do
    easy = Ethon::Easy.new
    easy.http_request("127.0.0.1:#{FakeWeb.port}/?lang=ruby", :get, params: {author: "matz"}, headers: headers)
    easy.perform
  end

  let(:post_request) do
    easy = Ethon::Easy.new
    easy.http_request("127.0.0.1:#{FakeWeb.port}/data?lang=ruby", :post, body: "author=Matz")
    easy.perform
  end
  let(:post_json) do
    easy = Ethon::Easy.new
    easy.http_request("127.0.0.1:#{FakeWeb.port}/json",
      :post,
      headers: {"Content-Type" => "application/json; charset=UTF-8"},
      body: JSON.generate({"lang" => "Ruby", "author" => "Matz"}))
    easy.perform
  end

  it_behaves_like "an inspected HTTP client", "curb"
end
