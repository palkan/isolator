# frozen_string_literal: true

require "webrick"
require "logger"

module FakeWeb
  def self.port
    server.config[:Port]
  end

  def self.url
    "http://127.0.0.1:#{port}"
  end

  def self.requests
    @requests ||= Queue.new
  end

  def self.server
    @server ||= WEBrick::HTTPServer.new(
      BindAddress: "127.0.0.1",
      Port: 0,
      Logger: Logger.new(IO::NULL),
      AccessLog: []
    ).tap do |server|
      server.mount_proc "/" do |req, res|
        requests << req.request_method
        res["content-type"] = "text/html;charset=utf-8"
        case [req.request_method, req.path]
        when ["GET", "/redirect"]
          res.status = 302
          res["location"] = "/?redirected=true"
        when ["GET", "/unavailable"]
          res.status = 503
        when ["GET", "/stream"]
          res.chunked = true
          res.body = ->(out) {
            out.write("first")
            out.write("second")
          }
        when ["GET", "/"]
          res.status = 200
          res.body = "OK"
        when ["POST", "/data"]
          res.status = 201
          res.body = "Created"
        when ["POST", "/json"]
          res.status = 200
          res["content-type"] = "text/json"
          res.body = '{"status":"OK"}'
        else
          res.status = 404
        end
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
