# frozen_string_literal: true

require "isolator/adapters/http/traffic_inspector"

require "isolator/adapters/http/webmock" if defined?(::WebMock)
