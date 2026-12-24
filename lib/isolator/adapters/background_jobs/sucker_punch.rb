# frozen_string_literal: true

class Isolator::Adapters::SuckerPunch < Isolator::Adapter
  module Extension
    def find_or_create(...)
      Isolator::Adapters::SuckerPunch.check(...)
      super
    end
  end

  def self.install
    ::SuckerPunch::Queue.singleton_class.prepend(Extension)
  end

  attr_reader :arguments

  def initialize(*arguments)
    @arguments = arguments
  end

  def exception_class = Isolator::BackgroundJobError

  def details = arguments.compact.join(", ")
end

Isolator.register_adapter(:sucker_punch, Isolator::Adapters::SuckerPunch)
