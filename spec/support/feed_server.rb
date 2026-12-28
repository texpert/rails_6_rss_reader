# frozen_string_literal: true

# A local HTTP server for the examples that request a feed. Capybara has no call that stops a server,
# so the suite starts each of the two servers one time. Each example gives its Rack application to a server.
class FeedServer
  def self.first = @first ||= new
  def self.second = @second ||= new

  attr_reader :port

  # Starts the server at the first call. The server then passes each request to the given application.
  def serve(app)
    @app = app
    @port ||= Capybara::Server.new(self).boot.port
    self
  end

  delegate :call, to: :@app
end
