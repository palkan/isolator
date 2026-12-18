# frozen_string_literal: true

require "spec_helper"

describe Net::HTTP do
  def get_request
    uri = URI.parse("#{FakeWeb.url}/?lang=ruby&author=matz")
    Net::HTTP.get(uri)
  end

  def get_request_dynamic_params
    uri = URI.parse("#{FakeWeb.url}/")
    uri.query = URI.encode_www_form(lang: "ruby", author: "matz")
    Net::HTTP.get(uri)
  end

  def post_request
    uri = URI.parse("#{FakeWeb.url}/data?lang=ruby")
    http = Net::HTTP.new(uri.host, uri.port)
    request = Net::HTTP::Post.new(uri.request_uri)
    request.set_form_data("author" => "Matz")
    http.request(request)
  end

  def post_json
    uri = URI.parse("#{FakeWeb.url}/json")
    hash = {"lang" => "Ruby", "author" => "Matz"}
    http = Net::HTTP.new(uri.host, uri.port)
    request = Net::HTTP::Post.new(uri.request_uri, "Content-Type" => "text/json")
    request.body = JSON.generate(hash)
    http.request(request)
  end

  it_behaves_like "an inspected HTTP client", "net_http"
end
