# frozen_string_literal: true

warn "script started"
url = URI(ENV.fetch("URL"))
puts Net::HTTP.get(url)
Isolator.config.raise_exceptions = true
begin
  ActiveRecord::Base.transaction do
    ActiveRecord::Base.connection.execute("SELECT 1")
    Net::HTTP.get(url)
  end
rescue Isolator::HTTPError
  puts "blocked"
end
