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

    # Route through Rails' own router, so every topic and post route variant and
    # format is covered without a hand-kept list of paths.
    def hidden_content?(env)
      return false if !%w[GET HEAD].include?(env["REQUEST_METHOD"])

      params = Rails.application.routes.recognize_path(env["PATH_INFO"], method: :get)
      topic_id =
        case params[:controller]
        when "topics"
          params[:topic_id] || params[:id]
        when "posts"
          params[:topic_id] || (params[:id] && Post.where(id: params[:id]).pick(:topic_id))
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
