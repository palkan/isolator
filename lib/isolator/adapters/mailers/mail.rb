# frozen_string_literal: true

class Isolator::Adapters::Mailer < Isolator::Adapter
  module Extension
    def deliver(...)
      Isolator::Adapters::Mailer.check(self)
      super
    end
  end

  def self.install
    ::Mail::Message.prepend(Extension)
  end

  def self.ignored?(_message) = super()
  private_class_method :ignored?

  attr_reader :message

  def initialize(message)
    @message = message
  end

  def exception_class = Isolator::MailerError

  def details
    "From: #{message.from}\nTo: #{message.to}\nSubject: #{message.subject}"
  end
end

Isolator.register_adapter(:mailer, Isolator::Adapters::Mailer)
