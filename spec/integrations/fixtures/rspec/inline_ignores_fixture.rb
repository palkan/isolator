# frozen_string_literal: true

require "isolator/core"
require "tmpdir"

class ExampleAdapter < Isolator::Adapter
end

class OtherAdapter < Isolator::Adapter
end

Isolator.register_adapter(:example, ExampleAdapter, install: false)
Isolator.register_adapter(:other, OtherAdapter, install: false)

describe "Inline ignores" do
  around do |example|
    Dir.mktmpdir do |root|
      Dir.chdir(root) do
        Dir.mkdir("app")
        Dir.mkdir("lib")
        Dir.mkdir("extras")
        Isolator.config.raise_exceptions = true
        Isolator.incr_transactions!(42)
        example.run
      ensure
        Isolator.config.inline_ignores = false
        Isolator.clear_transactions!
      end
    end
  end

  it "opts in and handles require and load under the default directories" do
    Dir.mkdir("app/models")
    source = "ExampleAdapter.check # isolator:disable example -- intentional"
    File.write("app/models/item.rb", source)
    File.write("lib/item.rb", source)
    File.write("extras/item.rb", source)
    expect { load "./lib/item.rb" }.to raise_error(Isolator::UnsafeOperationError)

    Isolator.configure { |config| config.inline_ignores = true }
    expect(require(File.expand_path("app/models/item.rb"))).to be(true)
    expect(load("./lib/item.rb")).to be(true)
    expect { load "./extras/item.rb" }.to raise_error(Isolator::UnsafeOperationError)
  end

  it "checks only configured paths and matches the next physical line" do
    Isolator.config.inline_ignores = ["extras"]
    source = <<~CODE
      # isolator:disable-next-line example
      ExampleAdapter.check(
      )
    CODE
    File.write("extras/item.rb", source)
    File.write("app/item.rb", source)
    expect { load "./extras/item.rb" }.not_to raise_error
    expect { load "./app/item.rb" }.to raise_error(Isolator::UnsafeOperationError)
    File.write("extras/item.rb", source.sub("example\n", "example\n\n"))
    expect { load "./extras/item.rb" }.to raise_error(Isolator::UnsafeOperationError)
  end

  it "checks other adapters, neighboring lines and directive text in strings" do
    Isolator.config.inline_ignores = true
    File.write("app/item.rb", "OtherAdapter.check # isolator:disable example")
    expect { load "./app/item.rb" }.to raise_error(Isolator::UnsafeOperationError)
    File.write("app/item.rb", "ExampleAdapter.check # isolator:disable example\nExampleAdapter.check")
    expect { load "./app/item.rb" }.to raise_error(Isolator::UnsafeOperationError)
    File.write("app/item.rb", 'text = "# isolator:disable example"; ExampleAdapter.check')
    expect { load "./app/item.rb" }.to raise_error(Isolator::UnsafeOperationError)
  end

  it "replaces moved or removed directives without losing YAML or other files" do
    Isolator.config.inline_ignores = true
    File.write("rules.yml", "example:\n  - lib/other.rb:1\n")
    Isolator::Ignorer.prepare(path: "rules.yml")
    File.write("lib/other.rb", "def yaml_call = ExampleAdapter.check\ndef other_call = ExampleAdapter.check # isolator:disable example")
    load "./lib/other.rb"

    source = "def item_call = ExampleAdapter.check # isolator:disable example"
    File.write("app/item.rb", source)
    2.times { load "./app/item.rb" }
    expect { item_call }.not_to raise_error

    File.write("app/item.rb", "def stale_call = ExampleAdapter.check\n#{source}")
    load "./app/item.rb"
    expect { stale_call }.to raise_error(Isolator::UnsafeOperationError)
    expect { item_call }.not_to raise_error

    File.write("app/item.rb", "\ndef item_call = ExampleAdapter.check")
    load "./app/item.rb"
    expect { item_call }.to raise_error(Isolator::UnsafeOperationError)
    expect { yaml_call }.not_to raise_error
    expect { other_call }.not_to raise_error
  end

  it "removes only inline rules when disabled" do
    Isolator.config.inline_ignores = true
    File.write("app/item.rb", "def disabled_call = ExampleAdapter.check # isolator:disable example")
    load "./app/item.rb"
    expect { disabled_call }.not_to raise_error
    Isolator.config.inline_ignores = false
    expect { disabled_call }.to raise_error(Isolator::UnsafeOperationError)
  end

  it "keeps rules for adapters registered after the source loads" do
    Isolator.config.inline_ignores = true
    File.write("app/jobs.rb", "def enqueue_job = Isolator.adapters.active_job.check # isolator:disable active_job")
    load "./app/jobs.rb"
    Isolator.register_adapter(:active_job, Class.new(Isolator::Adapter), install: false)
    expect { enqueue_job }.not_to raise_error
    expect { Isolator.adapters.active_job.check }.to raise_error(Isolator::UnsafeOperationError)
  end
end
