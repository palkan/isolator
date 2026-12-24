# frozen_string_literal: true

require "spec_helper"

describe Isolator::Notifier do
  describe "#call" do
    let(:exception) { Isolator::HTTPError.new("test exception") }

    subject { described_class.new(exception).call }

    it "keeps the first five locations by default" do
      expect { subject }.to raise_error(Isolator::HTTPError) do |error|
        expect(error.backtrace_locations.size).to eq 5
        expect(error.backtrace_locations.first.path).to eq __FILE__
        expect(error.backtrace).to eq error.backtrace_locations.map(&:to_s)
      end
    end

    it "supports unlimited backtraces and explicit backtraces" do
      Isolator.config.backtrace_limit = nil
      frames = caller_locations
      expect(frames.size).to be > 5
      expect { described_class.new(exception, frames).call }.to raise_error(Isolator::HTTPError) do |error|
        expect(error.backtrace).to eq frames.map(&:to_s)
      end
    end

    it "filters once when logging, reporting and raising" do
      reported = []
      Isolator.config.report = ->(error) { reported << error }
      logger = instance_double("Logger", warn: nil)
      Isolator.config.logger = logger
      calls = 0
      Isolator.config.backtrace_filter = lambda do |locations|
        calls += 1
        locations.take(1)
      end

      expect { subject }.to raise_error(Isolator::HTTPError) do |error|
        expect(logger).to have_received(:warn).with(include(error.backtrace.first))
        expect(reported).to eq [error]
        expect(reported.first).to equal(error)
      end
      expect(calls).to eq 1
    end

    it "reports an exception with its filtered backtrace without logging or raising" do
      reports = []
      Isolator.config.raise_exceptions = false
      Isolator.config.backtrace_limit = 1
      Isolator.config.report = ->(error) { reports << [error, error.backtrace_locations] }

      subject

      expect(reports.size).to eq 1
      error, locations = reports.first
      expect(error).to equal(exception)
      expect(locations.size).to eq 1
      expect(locations.first.path).to eq __FILE__
    end

    it "avoids recursive reporting and restores isolation" do
      Isolator.config.raise_exceptions = false
      calls = 0
      Isolator.config.report = lambda do |error|
        calls += 1
        Isolator::Adapter.check if calls == 1
      end

      Isolator.incr_transactions!(42)
      Isolator::Adapter.check
      expect(calls).to eq 1
      expect(Isolator).to be_enabled
    ensure
      Isolator.decr_transactions!(42)
    end

    it "skips backtrace capture without a consumer" do
      Isolator.config.raise_exceptions = false
      notifier = described_class.new(exception)
      notifier.call
      expect(notifier.backtrace).to be_nil
    end

    context "when logging to a logger" do
      let(:logger) { instance_double("Logger") }

      before do
        Isolator.configure do |config|
          config.logger = logger
          config.backtrace_filter = lambda do |_backtrace|
            ["first/line/of/backtrace", "second/line/of/backtrace"]
          end
          config.raise_exceptions = false
        end
        allow(logger).to receive(:warn)
      end

      specify do
        subject

        expect(logger).to have_received(:warn).with(<<~MSG.chomp)
          [ISOLATOR EXCEPTION]
          test exception
            ↳ first/line/of/backtrace
            ↳ second/line/of/backtrace
        MSG
      end

      context "when logging non-utf8 details" do
        let(:exception) do
          job_args = ["abc123", "\xff".dup.force_encoding(Encoding::ASCII_8BIT)] # rubocop:disable Performance/UnfreezeString
          details = "MyJob (#{job_args.join(", ")})"

          Isolator::HTTPError.new(details)
        end

        specify do
          subject

          expect(logger).to have_received(:warn).once
          expect(logger).to have_received(:warn).with(%r{- first/line/of/backtrace})
        end
      end
    end
  end
end
