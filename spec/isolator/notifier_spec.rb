# frozen_string_literal: true

require "spec_helper"

describe Isolator::Notifier do
  describe "#call" do
    let(:exception) { Isolator::HTTPError.new("test exception") }

    let(:uniform_notifier) do
      double(out_of_channel_notify: nil)
    end

    before do
      allow(UniformNotifier).to receive(:active_notifiers) { [uniform_notifier] }
    end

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

    it "filters once when both logging and raising" do
      logger = instance_double("Logger", warn: nil)
      Isolator.config.logger = logger
      calls = 0
      Isolator.config.backtrace_filter = lambda do |locations|
        calls += 1
        locations.take(1)
      end

      expect { subject }.to raise_error(Isolator::HTTPError) do |error|
        expect(logger).to have_received(:warn).with(include(error.backtrace.first))
      end
      expect(calls).to eq 1
    end

    context "when sending notifications without raising exception " do
      before do
        Isolator.configure do |config|
          config.send_notifications = true
          config.raise_exceptions = false
        end
      end

      specify do
        notifier = described_class.new(exception)
        notifier.call
        expect(notifier.backtrace).to be_nil

        expect(uniform_notifier).to have_received(
          :out_of_channel_notify
        ).with(
          exception.message
        )
      end
    end

    context "when raising exceptions and not sending notifications" do
      before do
        Isolator.configure do |config|
          config.raise_exceptions = true
          config.send_notifications = false
        end
      end

      specify(aggregate_failures: true) do
        expect { subject }.to raise_error(Isolator::HTTPError)
        expect(uniform_notifier).to_not have_received(:out_of_channel_notify)
      end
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
