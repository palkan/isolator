# frozen_string_literal: true

class Isolator::Adapters::Resque < Isolator::Adapter
  module Extension
    def enqueue(...)
      Isolator::Adapters::Resque.check(...)
      super
    end
  end

  def self.install
    ::Resque.singleton_class.prepend(Extension)
  end

  attr_reader :arguments

  def initialize(*arguments)
    @arguments = arguments
  end

  def exception_class = Isolator::BackgroundJobError

  def details = arguments.join(", ")
end

Isolator.register_adapter(:resque, Isolator::Adapters::Resque)
