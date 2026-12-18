# frozen_string_literal: true

require "spec_helper"

describe "Net HTTP integration" do
  let(:uri) { URI.parse("#{FakeWeb.url}/?lang=ruby&author=matz") }

  describe "#get" do
    it "blocks requests within a transaction" do
      User.transaction do
        User.first

        expect { Net::HTTP.get(uri) }.to raise_error(Isolator::HTTPError, %r{GET 127\.0\.0\.1:#{uri.port}/\?lang=ruby&author=matz})
      end
    end

    it "allows requests outside a transaction" do
      expect(Net::HTTP.get(uri)).to eq("OK")
    end
  end
end
