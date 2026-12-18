# frozen_string_literal: true

require "webrick"
require "logger"

module FakeWeb
  def self.url
    "http://127.0.0.1:#{server.config[:Port]}/"
  end

  def self.server
    @server ||= WEBrick::HTTPServer.new(
      BindAddress: "127.0.0.1",
      Port: 0,
      Logger: Logger.new(IO::NULL),
      AccessLog: []
    ).tap do |server|
      server.mount_proc "/" do |_, res|
        res.status = 200
        res.body = "OK"
      end
    end
  end
end

RSpec.configure do |config|
  server_thread = nil

  config.before(:suite) do
    server = FakeWeb.server
    started = Queue.new
    server.config[:StartCallback] = -> { started << true }
    server_thread = Thread.new { server.start }
    started.pop
  end

  config.after(:suite) do
    FakeWeb.server.shutdown
    server_thread&.join
  end
end
