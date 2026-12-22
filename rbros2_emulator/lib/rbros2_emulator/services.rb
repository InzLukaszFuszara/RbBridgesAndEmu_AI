# frozen_string_literal: true

module RbROS2Emulator
  # Identifies a request: the client that sent it and its number.
  RequestId = Struct.new(:writer_guid, :sequence_number)

  # Connection of a service server: a queue of requests and the block that answers them.
  class ServiceLink # :nodoc:
    attr_reader :node, :name, :type

    def initialize(node, name, type, qos, &answer)
      @node = node
      @name = name
      @type = type
      @qos = qos
      @answer = answer
      @requests = []
    end

    def context = node.context
    def ready? = !@requests.empty?
    def priority = 2

    def receive(request, id)
      node.busy(self)
      @requests << [request, id]
      @requests.shift if @qos.limit && @requests.size > @qos.limit
    end

    def take = Graph.synchronize { @requests.shift }

    def execute
      request, id = take
      request && @answer.call(request, id)
    end

    def respond(id, response)
      response = response.copy
      Graph.synchronize do
        client = Graph[:clients].find { |one| one.gid == id.writer_guid }
        client&.receive(response, id.sequence_number)
        Graph.wake
      end
    end
  end

  # Connection of a client: the futures of the sent requests and a queue of responses.
  class ClientLink # :nodoc:
    attr_reader :node, :name, :type, :gid

    def initialize(node, name, type)
      @node = node
      @name = name
      @type = type
      @gid = [object_id, 1].pack('Q<2').bytes
      @pending = {}
      @responses = []
      @sequence = 0
    end

    def context = node.context
    def ready? = !@responses.empty?
    def priority = 3

    def receive(response, sequence)
      node.busy(self)
      @responses << [response, sequence]
    end

    def take = Graph.synchronize { @responses.shift }

    def send_request(request, callback)
      request = request.copy
      Graph.synchronize do
        id = RequestId.new(gid, @sequence += 1)
        future = @pending[@sequence] = Future.new(id.sequence_number, callback)
        Graph.service(name)&.receive(request, id)
        Graph.wake
        future
      end
    end

    def execute
      response, sequence = take
      @pending.delete(sequence)&.complete(response) if response
    end

    def forget_request(sequence) = !@pending.delete(sequence).nil?

    # Forgets all requests and returns their number.
    def forget_requests = @pending.size.tap { @pending.clear }
  end

  # Result that arrives later (<tt>std::shared_future</tt>).
  class Future
    attr_reader :request_id

    def initialize(request_id, callback) # :nodoc:
      @request_id = request_id
      @callback = callback
      @ready = false
    end

    def valid? = true

    # Waits for the result and returns it. Another thread has to run the executor.
    def get
      wait
      @value
    end

    def wait
      wait_for(nil)
      nil
    end

    # Waits at most +duration+; returns +:ready+ or +:timeout+.
    def wait_for(duration)
      deadline = duration && (Graph.now + duration.nanoseconds)
      Graph.synchronize do
        until @ready
          remaining = deadline && (deadline - Graph.now)
          return :timeout if remaining && !remaining.positive?

          Graph.wait(remaining)
        end
      end
      :ready
    end

    def ready? = @ready # :nodoc:

    def complete(value) # :nodoc:
      Graph.synchronize do
        @value = value
        @ready = true
        Graph.wake
      end
      @callback&.call(self)
    end
  end

  # Service server created by Node#create_service.
  class Service
    # Service class with +Request+ and +Response+.
    attr_reader :service_type

    def initialize(link) # :nodoc:
      @link = link
      @service_type = link.type
    end

    def service_name = @link.name

    # Takes a request without an executor: <tt>[request, request_id]</tt> or +nil+.
    def take_request = @link.take

    # Answers a request, also after the block of the service has returned.
    def send_response(request_id, response)
      @link.respond(request_id, service_type::Response.coerce(response))
    end
  end

  # Service client created by Node#create_client.
  class Client
    # Service class with +Request+ and +Response+.
    attr_reader :service_type

    def initialize(link) # :nodoc:
      @link = link
      @service_type = link.type
    end

    def service_name = @link.name
    def service_is_ready? = !Graph.service(service_name).nil?

    # Waits for the service at most +timeout+ (Duration, +nil+ for no limit).
    def wait_for_service(timeout = nil)
      deadline = timeout && (Graph.now + timeout.nanoseconds)
      Graph.synchronize do
        until service_is_ready?
          remaining = deadline && (deadline - Graph.now)
          return false if !@link.context.valid? || (remaining && !remaining.positive?)

          Graph.wait(remaining)
        end
      end
      true
    end

    # Sends +request+ (a Request or a Hash) and returns a Future. The block receives the Future
    # when the response comes.
    def async_send_request(request, &callback)
      @link.send_request(service_type::Request.coerce(request), callback)
    end

    # Takes a response without an executor: <tt>[response, request_id]</tt> or +nil+.
    def take_response
      response, sequence = @link.take
      response && [response, RequestId.new(@link.gid, sequence)]
    end

    # Forgets the request of +future+ (a Future or its number).
    def remove_pending_request(future)
      @link.forget_request(future.is_a?(Future) ? future.request_id : future)
    end

    def prune_pending_requests = @link.forget_requests
  end
end
