begin
  require "mcp"
rescue LoadError
  raise Oba::SetupError.new("MCP servers need one more gem", hint: "Run: bundle add mcp")
end

module Oba
  # An MCP server: lets programs with an AI, such as Claude Code or Cursor, use the tools in ai/.
  #
  #   # api/mcp/post.rb
  #   kind :mcp
  #   oauth true                                              # people can log in to it with the browser, see oauth.rb
  #   about "Finds and adds the user's notes."                # tells the AI what this server is for
  #   tools { [FindNotes.new(current_user), AddNote.new(current_user)] }
  #
  # The official gem speaks the protocol, in its old and new versions. Every request stands alone, so any
  # process can answer it. Access, tokens and limits work like everywhere in api/.
  class MCP < Endpoint
    blocks :tools
    OPEN = %i[public guest].freeze # access without a user

    class << self
      def about(text = nil) = text ? @about = text : @about

      # `oauth true` lets programs log in with the browser. API tokens work with and without it.
      def oauth(value) = @oauth = value
      def oauth? = @oauth == true

      def check!(route)
        super
        if oauth? && OPEN.include?(route.access.keys.first)
          raise SetupError.new("#{route.file} has `oauth true`, but needs no login", hint: "Use `access :user`, or remove the line `oauth true`.")
        end
        return if route.side == :api && route.method == "POST"
        raise SetupError.new("#{route.file} can't be an MCP server", "#{route.method} #{route.pattern}",
          hint: "Programs send a token and use POST. Move it into api/, such as api/mcp/post.rb.")
      end
    end

    private

    def challenge = self.class.oauth? ? OAuth.challenge(request) : super

    def answer
      header "cache-control", "no-store"
      transport = ::MCP::Server::Transports::StreamableHTTPTransport.new(server, stateless: true, enable_json_response: true,
        serve_subscriptions_listen: false, **browser_rules)
      transport.call(request.env)
    end

    def server
      # oba checks the input itself, with the same messages as in a form.
      configuration = ::MCP::Configuration.new(exception_reporter: method(:report), validate_tool_call_arguments: false)
      ::MCP::Server.new(name: Oba.site.name, instructions: self.class.about, tools: tools.map { describe(it) }, capabilities: { tools: {} }, configuration:)
    end

    # A website can't know a visitor's token, so only a server without tokens needs a check: a page that points its own
    # name at this computer ("DNS rebinding") could otherwise use it.
    def browser_rules
      return { dns_rebinding_protection: false } unless OPEN.include?(@route.access.keys.first)
      { allowed_hosts: [URI(Oba.site.url).host], allowed_origins: :any }
    end

    def describe(tool)
      raise ArgumentError, "#{@route.file}: `tools` must return a list of tools, such as [AddNote.new(current_user)]" unless tool.is_a?(AI::Tool)
      name = tool.class.tool_name
      ::MCP::Tool.define(name:, description: tool.class.about, input_schema: tool.class.input.to_json_schema(all_required: false)) do |values|
        text, failed = tool.use(values)
        Oba.log.info("MCP tool", tool: name, failed:)
        ::MCP::Tool::Response.new([{ type: "text", text: }], error: failed)
      end
    end

    # A wrong request is the other program's mistake, and it gets an answer that says so.
    def report(error, _context) = error.is_a?(::MCP::Server::RequestHandlerError) ? nil : Oba.log.exception(error)
  end
end
