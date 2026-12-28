# frozen_string_literal: true

require "spec_helper"

describe "Rails runner sandbox" do
  before { FakeWeb.requests.clear }

  def run_command(*, sandbox: nil, disabled: false, stdin: "")
    env = {
      "DATABASE_URL" => "sqlite3::memory:",
      "ISOLATOR_SANDBOX" => sandbox,
      "DISABLE_BY_DEFAULT" => disabled ? "1" : nil,
      "URL" => FakeWeb.url
    }
    Open3.capture3(env, RbConfig.ruby, "-e", 'APP_PATH = File.expand_path("application.rb"); require "rails/commands"',
      *, stdin_data: stdin, chdir: File.expand_path("fixtures/runner", __dir__))
  end

  it "exposes the same configuration in Rails and blocks requests before dispatch" do
    out, err, status = run_command("runner", <<~RUBY)
      abort unless Rails.application.config.isolator.equal?(Isolator.config)
      if defined?(Ractor) && Ractor.respond_to?(:shareable_proc)
        abort unless Ractor.new { Isolator.sandbox? }.value
      end
      puts JSON.generate([Isolator.config.backtrace_limit, Isolator.sandbox?, Isolator.within_transaction?])
      Net::HTTP.get(URI(ENV.fetch("URL")))
    RUBY
    expect(status).not_to be_success
    expect(err).to include("Isolator::HTTPError", "sandbox")
    expect(out).to eq("[12,true,false]\n")
    expect(FakeWeb.requests).to be_empty
  end

  it "protects stdin, even in a new thread or fiber and after commit" do
    out, err, status = run_command("r", "-", stdin: <<~RUBY)
      Isolator.adapters.http.ignore_if { true }
      def request
        Net::HTTP.get(URI(ENV.fetch("URL")))
      rescue Isolator::HTTPError
        :blocked
      end

      db = ActiveRecord::Base.connection
      db.execute("CREATE TABLE items (id INTEGER)")
      db.transaction do
        db.execute("INSERT INTO items VALUES (1)")
        ActiveRecord.after_all_transactions_commit { puts request }
      end
      puts db.select_value("SELECT COUNT(*) FROM items")
      puts Thread.new { request }.value, Fiber.new { request }.resume, Isolator.disable { request }
    RUBY
    expect(status).to be_success, err
    expect(out.lines.map(&:chomp)).to eq(%w[blocked 1 blocked blocked blocked])
    expect(FakeWeb.requests).to be_empty
  end

  it "warns before running a file with protection explicitly disabled and keeps transaction checks" do
    out, err, status = run_command("runner", "request.rb", sandbox: "off")
    expect(status).to be_success, err
    expect(err).to match(/WARNING.*ISOLATOR_SANDBOX=off.*script started/m)
    expect(out).to eq("OK\nblocked\n")
    expect(FakeWeb.requests.size).to eq(1)
  end

  it "honors the app default and allows an explicit opt-in" do
    [nil, "on"].each do |sandbox|
      out, err, status = run_command("runner", "puts Isolator.sandbox?", disabled: true, sandbox:)
      expect(status).to be_success, err
      expect(out).to eq("#{sandbox == "on"}\n")
      expect(err).not_to include("WARNING")
    end
  end

  if Gem.find_files("rails/commands/query/query_command.rb").any?
    it "keeps Rails query output machine-readable" do
      out, err, status = run_command("query", "[Isolator.sandbox?]")
      expect(status).to be_success, err
      expect(JSON.parse(out).fetch("rows")).to eq([[true]])
    end
  end

  it "rejects invalid overrides before running code" do
    out, err, status = run_command("runner", "puts :unexpected", sandbox: "of")
    expect(status).not_to be_success
    expect(err).to include("ISOLATOR_SANDBOX")
    expect(out).to be_empty
  end
end
