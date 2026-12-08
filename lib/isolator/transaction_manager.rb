# frozen_string_literal: true

module Isolator
  # A registered transaction (a snapshot taken at registration)
  TransactionRegistration = Struct.new(:type, :connection_id, :owner, :depth, :threshold, keyword_init: true) do
    def real?
      type == :real
    end

    def full_depth
      # The threshold includes the first real transaction, hence -1
      depth + threshold - 1
    end
  end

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

  # Stores values per execution context (thread or fiber), uses ActiveSupport::IsolatedExecutionState when available
  class ExecutionStateProxy < ThreadStateProxy
    def [](key)
      return super unless isolated_execution_state?

      ::ActiveSupport::IsolatedExecutionState[:"#{prefix}#{key}"]
    end

    def []=(key, value)
      if isolated_execution_state?
        ::ActiveSupport::IsolatedExecutionState[:"#{prefix}#{key}"] = value
      else
        super
      end
    end

    private

    def isolated_execution_state?
      defined?(::ActiveSupport::IsolatedExecutionState) ? true : false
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

  # Global map: all transactions (wrappers and real ones) per connection.
  # Local map (per execution context, see ExecutionStateProxy): real transactions owned by the current context.
  class TransactionsMap < ConnMap
    def initialize
      super(0)

      @state = ExecutionStateProxy.new("isolator_txns")
    end

    def clear
      super
      local.clear
    end

    def local
      @state[:tx] ||= ConnMap.new(0)
    end
  end

  # Keeps track of transaction counts per connection and
  # thresholds (how many nested transactions are allowed)
  class TransactionManager
    attr_reader :thresholds, :transactions

    def initialize
      @thresholds = ConnSyncMap.new(1)
      @transactions = TransactionsMap.new
    end

    # Counts a new transaction for the connection and classifies it:
    # transactions below the threshold are wrappers, the rest are real and owned by the current context
    def register(connection_id)
      position = transactions.incr!(connection_id)
      threshold = thresholds[connection_id]

      if position < threshold
        return TransactionRegistration.new(type: :wrapper, connection_id: connection_id, depth: 0, threshold: threshold)
      end

      owner = transactions.local
      depth = owner.incr!(connection_id)

      TransactionRegistration.new(type: :real, connection_id: connection_id, owner: owner, depth: depth, threshold: threshold)
    end

    # Builds a registration for the connection's last transaction when it wasn't tracked
    # (i.e., adapters without a transaction stack): real if the current context still owns real transactions
    def last_registration(connection_id)
      threshold = thresholds[connection_id]
      owner = transactions.local

      # Within a single context, real transactions are always on top of wrappers,
      # so the last one is real as long as the context still owns real ones.
      unless owner[connection_id] > 0
        return TransactionRegistration.new(type: :wrapper, connection_id: connection_id, depth: 0, threshold: threshold)
      end

      TransactionRegistration.new(type: :real, connection_id: connection_id, owner: owner, depth: owner[connection_id], threshold: threshold)
    end

    # Uncounts the transaction. Returns the owner's remaining real transactions for the connection (nil for wrappers)
    def unregister(registration)
      transactions.decr!(registration.connection_id)
      return unless registration.real?

      registration.owner.decr!(registration.connection_id)
    end
  end
end
