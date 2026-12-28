# frozen_string_literal: true

require "spec_helper"

describe "Mailer adapter" do
  before do
    allow(Isolator).to receive(:within_transaction?) { true }
  end

  describe "#deliver_now" do
    it "exposes the message to ignore predicates" do
      adapter = Isolator.adapters.mailer
      predicate = adapter.ignore_if { |operation| operation.message.subject == "isolator test" }.last

      expect { SampleEmail.hello.deliver_now }.not_to raise_error
    ensure
      adapter.ignores.delete(predicate)
    end

    specify do
      expect { SampleEmail.hello.deliver_now }.to raise_error(Isolator::MailerError, /Subject: isolator test/)
    end
  end

  describe "#deliver_later" do
    specify do
      expect { SampleEmail.hello.deliver_later }.to raise_error(Isolator::BackgroundJobError, /SampleEmail/)
    end
  end
end
