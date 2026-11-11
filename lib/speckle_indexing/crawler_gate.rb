# frozen_string_literal: true

module ::SpeckleIndexing
  # Decides "crawler" exactly as the anonymous page cache keys it (ADR-0001), so a
  # cached response can't cross between crawlers and people.
  class CrawlerGate
    def initialize(app)
      @app = app
    end

    def call(env)
      RequestState.active = true
      helper = Middleware::AnonymousCache::Helper.new(env)
      RequestState.crawler = helper.is_crawler? && !helper.has_auth_cookie?

      return not_found if SpeckleIndexing.crawler_request? && hidden_content?(env)

      @app.call(env)
    ensure
      RequestState.reset
    end

    private

    # Only paths that can name a topic or post are routed, so crawler requests for
    # assets and uploads skip the lookup.
    CONTENT_PATH = %r{\A/(?:t|n|p|raw|posts)/}

    # Rails' own router supplies the topic or post id, so route variants and
    # formats need no list of their own.
    def hidden_content?(env)
      return false if !%w[GET HEAD].include?(env["REQUEST_METHOD"])
      return false if !env["PATH_INFO"].match?(CONTENT_PATH)

      params = Rails.application.routes.recognize_path(env["PATH_INFO"], method: :get)
      topic_id = params[:topic_id]
      topic_id ||= params[:id] if params[:controller] == "topics"
      if topic_id.blank? && params[:controller] == "posts"
        post_id = params[:post_id] || params[:id]
        topic_id = Post.where(id: post_id).pick(:topic_id) if post_id.present?
      end

      topic_id.present? &&
        SpeckleIndexing.hidden_category?(Topic.where(id: topic_id).pick(:category_id))
    rescue ActionController::RoutingError
      false
    end

    def not_found
      [404, { "Content-Type" => "text/plain" }, ["Not Found"]]
    end
  end
end
