# frozen_string_literal: true

require "spec_helper"

describe "Ignorer" do
  let(:todo_temp_file) { Tempfile.new(".isolator_todo.yml") }
  let(:todo_path) { todo_temp_file.path }

  let(:foo) { Class.new(Isolator::Adapter) }
  let(:bar) { Class.new(Isolator::Adapter) }

  after { Isolator.instance_variable_set(:@adapters, @original_adapters) }

  before do
    @original_adapters = Isolator.adapters
    Isolator.instance_variable_set(:@adapters, Isolator::SimpleHashie.new.freeze)
    Isolator.register_adapter(:todo_foo_adapter, foo, install: false)
    Isolator.register_adapter(:todo_bar_adapter, bar, install: false)
    allow(Isolator).to receive(:within_transaction?).and_return(true)
  end

  specify do
    expect { foo.check }.to raise_error(Isolator::UnsafeOperationError)
    expect { bar.check }.to raise_error(Isolator::UnsafeOperationError)
  end

  shared_examples "todos filter" do
    context "exact files paths todos" do
      before do
        todo_temp_file.write(%(
          todo_foo_adapter:
            - spec/isolator/ignorer_spec.rb:42
          sidekiq:
            - spec/isolator/ignorer_spec.rb:46
        ))
        todo_temp_file.close

        prepare
      end

      it "doesn't raise when ignored" do
        expect { foo.check }.not_to raise_error
      end

      it "raise when wrong operator is ignored" do
        expect { bar.check }.to raise_error(Isolator::UnsafeOperationError)
      end
    end

    context "wildcard glob pattern todos" do
      before do
        todo_temp_file.write(%(
          todo_foo_adapter:
            - spec/isolator/**/*.rb
        ))
        todo_temp_file.close

        prepare
      end

      it "doesn't raise when ignored" do
        expect { foo.check }.not_to raise_error
      end
    end

    context "common yml alias reused in multiple adapters in todos" do
      before do
        todo_temp_file.write(%(
          common: &common
            - spec/isolator/**/*.rb

          todo_foo_adapter: *common
          todo_bar_adapter: *common
        ))
        todo_temp_file.close

        prepare
      end

      it "doesn't raise when ignored", :aggregate_failures do
        expect { foo.check }.not_to raise_error
        expect { bar.check }.not_to raise_error
      end
    end
  end

  it_behaves_like "todos filter" do
    let(:prepare) { Isolator::Ignorer.prepare(path: todo_path) }
  end

  context "when the file is not parsed to a hash" do
    before do
      todo_temp_file.close
    end

    it "raises an error" do
      expect { Isolator::Ignorer.prepare(path: todo_path) }.to raise_error(
        Isolator::Ignorer::ParseError, /Unable to parse ignore config file #{todo_path}. Expected Hash, got (NilClass|FalseClass)./
      )
    end
  end

  # TODO: remove when load_ignore_config is deprecated
  context "using deprecated 'load_ignore_config' interface method" do
    before do
      expect(Isolator).to(
        receive(:warn).with(
          "[DEPRECATION] `load_ignore_config` is deprecated. Please use `Isolator::Ignorer.prepare` instead."
        )
      )
    end

    it_behaves_like "todos filter" do
      let(:prepare) { Isolator.load_ignore_config(todo_path) }
    end
  end
end

describe "Structured ignore rules" do
  let(:http) { Class.new(Isolator::Adapters::HTTP) }
  let(:active_job) { Class.new(Isolator::Adapters::ActiveJob) }
  let(:request) do
    TrafficInspector::Request.new(method: :post, scheme: :https, host: "api.example.org",
      port: 443, path: "/events?debug=1", client: :net_http)
  end

  before do
    allow(Isolator).to receive(:adapters).and_return("http" => http, "active_job" => active_job)
    allow(Isolator).to receive(:within_transaction?).and_return(true)
  end

  def prepare(yaml)
    Tempfile.create("ignores") do |file|
      file.write(yaml)
      file.flush
      Isolator::Ignorer.prepare(path: file.path)
    end
  end

  def publish(req)
    req.then { |request| http.check(request) }
  end

  alias_method :deliver, :publish

  it "matches a single HTTP client ID together with the host" do
    prepare(<<~YAML)
      http:
        - client: vcr
          host: api.example.org
    YAML

    expect { publish(request.with(client: :vcr)) }.not_to raise_error
    expect { publish(request.with(client: :vcr, host: "other.org")) }.to raise_error(Isolator::HTTPError)
    expect { publish(request) }.to raise_error(Isolator::HTTPError, %r{Details: \[net_http\] POST api\.example\.org:443/events})
  end

  it "matches the HTTP method, exact host and path without the query" do
    prepare(<<~YAML)
      http:
        - method: POST
          host: api.example.org
          path: /events
    YAML

    expect { publish(request) }.not_to raise_error
    expect { publish(request.with(method: :get)) }.to raise_error(Isolator::HTTPError)
    expect { publish(request.with(host: "sub.api.example.org")) }.to raise_error(Isolator::HTTPError)
    expect { publish(request.with(path: "/events/1")) }.to raise_error(Isolator::HTTPError)
  end

  it "combines operation fields and the defining method inside a block beyond the report limit" do
    Isolator.config.backtrace_limit = 1
    prepare(<<~YAML)
      http:
        - file: spec/**/ignorer_spec.rb
          caller: publish
          host: api.example.org
    YAML

    expect { deliver(request) }.not_to raise_error
    expect { http.check(request) }.to raise_error(Isolator::HTTPError)
    expect { publish(request.with(host: "other.org")) }.to raise_error(Isolator::HTTPError)
  end

  it "requires file and method to match the same frame" do
    prepare(<<~YAML)
      http:
        - file: lib/isolator/adapter.rb
          caller: publish
    YAML
    expect { publish(request) }.to raise_error(Isolator::HTTPError)
  end

  it "matches a job class without hiding a different job in the same batch" do
    prepare(<<~YAML)
      active_job:
        - job: ActiveJobWorker
    YAML
    job = ActiveJobWorker.new
    other = Class.new(ActiveJobWorker).new
    expect { active_job.check(job) }.not_to raise_error
    expect { active_job.check([job, job]) }.not_to raise_error
    expect { active_job.check([job, other]) }.to raise_error(Isolator::BackgroundJobError)
  end

  it "rejects unsupported fields before installing any rules" do
    expect { prepare("http:\n  - host: api.example.org\n  - job: Typo") }
      .to raise_error(Isolator::Ignorer::ParseError, /http.*job/)
    expect { publish(request) }.to raise_error(Isolator::HTTPError)
  end

  it "rejects empty rules" do
    expect { prepare("active_job: [{}]") }.to raise_error(Isolator::Ignorer::ParseError)
  end

  it "warns about unknown keys, including alias references, and installs valid rules" do
    expect do
      prepare(<<~YAML)
        paths: &shared
          - spec/isolator/ignorer_spec.rb
        http: *shared
        webmock: *shared
        active_jbo:
          - job: ActiveJobWorker
      YAML
    end.to output(/ignores.*unknown adapter.*webmock.*active_jbo/i).to_stderr
    expect { publish(request) }.not_to raise_error
  end

  it "accepts shared rule lists and built-in adapters that are unavailable" do
    expect do
      prepare(<<~YAML)
        shared_paths: &paths
          - app/models/user.rb
        http: *paths
        sidekiq: *paths
        resque:
          - app/jobs/import.rb
      YAML
    end.not_to output.to_stderr
  end
end
