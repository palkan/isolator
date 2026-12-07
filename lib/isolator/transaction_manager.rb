# frozen_string_literal: true

module Isolator
  class ThreadStateProxy
    attr_reader :prefix

    def initialize(prefix = "isolator_")
      @prefix = prefix
    end

    def [](key)
      Thread.current[:"#{prefix}#{key}"]
    end

    def []=(key, value)
      Thread.current[:"#{prefix}#{key}"] = value
    end
  end

  class ConnMap
    attr_reader :default

    def initialize(default = 0)
      @data = {}
      @default = default
    end

    def [](id)
      data[id] || default
    end

    def []=(id, val)
      data[id] = val
    end

    def default=(val) # rubocop:disable Style/TrivialAccessors
      @default = val
    end

    def delete(id)
      data.delete(id)
    end

    def incr!(id)
      if id == :default
        return @default += 1
      end

      if id == :all
        return data.transform_values!(&:succ)
      end

      data[id] ||= default
      data[id] += 1
    end

    def decr!(id)
      return @default -= 1 if id == :default

      if id == :all
        data.transform_values!(&:pred)
        data.reject! { |k, v| v.zero? }
        return
      end

      raise ArgumentError, "Unknown connection id: #{id}" unless data[id]

      data[id] -= 1
      data.delete(id) if data[id].zero?

      data[id] || 0
    end

    def clear
      data.clear
    end

    def each(&block)
      data.each(&block)
    end

    def inspect
      data.to_h.inspect
    end

    def to_h
      data.to_h
    end

    def key?(id)
      data.key?(id)
    end

    private

    attr_reader :data
  end

  class ConnSyncMap < ConnMap
    def initialize(default = 0)
      super
      @mu = Mutex.new
    end

    def [](id)
      sync { super }
    end

    def []=(id, val)
      sync { super }
    end

    def incr!(id)
      sync { super }
    end

    def decr!(id)
      sync { super }
    end

    def clear
      sync { super }
    end

    def default=(val)
      sync { super }
    end

    private

    attr_reader :mu

    def sync(&block)
      mu.synchronize(&block)
    end
  end

  class TransactionsMap < ConnMap
    def initialize
      super(0)

      @state = ThreadStateProxy.new("isolator_txns")
    end

    def incr!(conn_id)
      super
      local.incr!(conn_id)
    end

    def decr!(conn_id)
      super
      local.decr!(conn_id) if local.key?(conn_id)
    end

    def []=(id, val)
      super
      local[id] = val
    end

    def clear
      super
      local.clear
    end

    def local
      @state[:tx] ||= ConnMap.new(default)
    end
  end

  # Keeps track of transaction counts per connection and
  # thresholds (how many nested transactions are allowed)
  class TransactionManager
    attr_reader :thresholds, :transactions

    def initialize
      @current = ThreadStateProxy.new
      @thresholds = ConnSyncMap.new(1)
      @transactions = TransactionsMap.new
    end
  end
end
