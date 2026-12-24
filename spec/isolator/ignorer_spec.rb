# frozen_string_literal: true

require "spec_helper"

describe "Ignorer" do
  let(:todo_temp_file) { Tempfile.new(".isolator_todo.yml") }
  let(:todo_path) { todo_temp_file.path }

  let(:foo) { Class.new(Isolator::Adapter) }
  let(:bar) { Class.new(Isolator::Adapter) }

  before do
    allow(Isolator).to receive(:adapters).and_return(Isolator::SimpleHashie.new)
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
            - spec/isolator/ignorer_spec.rb:39
          wrong_adapter:
            - spec/isolator/ignorer_spec.rb:43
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
