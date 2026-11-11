# frozen_string_literal: true

describe "Keeping chosen categories out of search engines" do
  let(:crawler) { "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)" }
  let(:browser) do
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"
  end

  fab!(:archive) { Fabricate(:category, name: "Old answers") }
  fab!(:archive_child) { Fabricate(:category, name: "Old answers v2", parent_category: archive) }
  fab!(:current) { Fabricate(:category, name: "Help") }
  fab!(:hidden_post) do
    Fabricate(
      :post,
      topic: Fabricate(:topic, category: archive),
      raw: "an archived answer about the v1 connectors",
    )
  end
  fab!(:hidden_child_post) { Fabricate(:post, topic: Fabricate(:topic, category: archive_child)) }
  fab!(:visible_post) do
    Fabricate(
      :post,
      topic: Fabricate(:topic, category: current),
      raw: "a current answer about the v1 connectors",
    )
  end

  let(:hidden_topic) { hidden_post.topic }
  let(:visible_topic) { visible_post.topic }

  def as(user_agent, path, **opts)
    get path,
        headers: { "HTTP_USER_AGENT" => user_agent }.merge(opts.delete(:headers) || {}),
        **opts
  end

  def listed_topic_ids
    response.parsed_body.dig("topic_list", "topics").map { |t| t["id"] }
  end

  before do
    SiteSetting.speckle_indexing_hidden_from_search_categories = archive.id.to_s
    SiteSetting.speckle_indexing_enabled = true
    SearchIndexer.enable
    [hidden_post, hidden_child_post, visible_post].each { |p| SearchIndexer.index(p, force: true) }
  end

  it "runs ahead of the anonymous page cache, so a cached page never skips the gate" do
    names = Rails.application.middleware.map(&:name)
    gate = names.index("SpeckleIndexing::CrawlerGate")
    expect(gate).to be < names.index("Middleware::AnonymousCache")
    expect(
      names.index { |n| n.end_with?("MultisiteMiddleware", "RailsMultisite::Middleware") },
    ).to be < gate
  end

  context "when switched off" do
    before { SiteSetting.speckle_indexing_enabled = false }

    it "serves hidden topics to crawlers as before" do
      as crawler, hidden_topic.relative_url
      expect(response.status).to eq(200)
      expect(response.headers["X-Robots-Tag"].to_s).not_to include("noindex")
    end
  end

  describe "a hidden topic's own routes" do
    let(:routes) do
      [
        hidden_topic.relative_url,
        "/t/#{hidden_topic.id}.json",
        "#{hidden_topic.relative_url}.json",
        "#{hidden_topic.relative_url}/1",
        "/t/#{hidden_topic.slug}/#{hidden_topic.id}/print",
        "/t/#{hidden_topic.id}/posts.json",
        "/raw/#{hidden_topic.id}",
        "/raw/#{hidden_topic.id}/1",
        "/posts/#{hidden_post.id}.json",
        "/posts/#{hidden_post.id}/raw",
        "/posts/#{hidden_post.id}/replies.json",
        "/posts/#{hidden_post.id}/revisions/latest.json",
        "#{hidden_topic.relative_url}.rss",
        "/t/#{hidden_child_post.topic.id}.json",
      ]
    end

    before do
      SiteSetting.edit_history_visible_to_public = true
      hidden_post.revise(
        hidden_post.user,
        { raw: "an edited archived answer" },
        force_new_version: true,
      )
    end

    it "are not found for crawlers" do
      routes.each do |path|
        as crawler, path
        expect(response.status).to eq(404), "#{path} returned #{response.status}"
      end
    end

    it "work as before for people" do
      routes.each do |path|
        as browser, path
        expect(response.status).to eq(200), "#{path} returned #{response.status}"
      end
    end

    it "tell anything that does fetch them not to index" do
      as browser, hidden_topic.relative_url
      expect(response.headers["X-Robots-Tag"]).to include("noindex")
    end
  end

  describe "lists and feeds" do
    it "leave hidden topics out of latest and top for crawlers only" do
      [hidden_topic, visible_topic].each { |t| TopTopic.create!(topic_id: t.id, all_score: 10) }
      %w[/latest.json /top.json?period=all].each do |path|
        as crawler, path
        expect(listed_topic_ids).not_to include(hidden_topic.id), "crawler #{path}"
        expect(listed_topic_ids).to include(visible_topic.id), "crawler #{path}"

        as browser, path
        expect(listed_topic_ids).to include(hidden_topic.id), "browser #{path}"
      end
    end

    it "show crawlers an empty, noindexed hidden category" do
      as crawler, "/c/#{archive.slug}/#{archive.id}.json"
      expect(listed_topic_ids).to be_empty
      as crawler, "/c/#{archive.slug}/#{archive.id}"
      expect(response.headers["X-Robots-Tag"]).to include("noindex")
    end

    it "leave hidden topics out of the latest RSS feed for crawlers" do
      as crawler, "/latest.rss"
      expect(response.body).not_to include(hidden_topic.title)
      expect(response.body).to include(visible_topic.title)
    end

    it "leave hidden topics out of a hidden category's feed for crawlers" do
      as crawler, "/c/#{archive.slug}/#{archive.id}.rss"
      expect(response.body).not_to include(hidden_topic.title)
      as browser, "/c/#{archive.slug}/#{archive.id}.rss"
      expect(response.body).to include(hidden_topic.title)
    end

    it "leave hidden posts out of the site-wide posts feed for crawlers" do
      as crawler, "/posts.rss"
      expect(response.body).not_to include(hidden_topic.title)
      as browser, "/posts.rss"
      expect(response.body).to include(hidden_topic.title)
    end

    it "don't suggest hidden topics on a visible topic to crawlers" do
      as crawler, "/t/#{visible_topic.id}.json"
      suggested = response.parsed_body.fetch("suggested_topics", []).map { |t| t["id"] }
      expect(suggested).not_to include(hidden_topic.id)
    end
  end

  describe "tag pages, the categories page and user summaries" do
    it "leave hidden topics off a tag page for crawlers, not for people" do
      SiteSetting.tagging_enabled = true
      tag = Fabricate(:tag, name: "connectors")
      [hidden_topic, visible_topic].each { |t| t.tags << tag }

      as crawler, "/tag/connectors.json"
      expect(listed_topic_ids).to eq([visible_topic.id])
      as browser, "/tag/connectors.json"
      expect(listed_topic_ids).to contain_exactly(hidden_topic.id, visible_topic.id)
    end

    it "don't feature hidden topics on the categories page for crawlers" do
      CategoryFeaturedTopic.feature_topics
      featured = ->(agent) do
        as agent, "/categories.json", params: { include_subcategories: true }
        response
          .parsed_body
          .dig("category_list", "categories")
          .flat_map { |c| (c["topics"] || []).map { |t| t["id"] } }
      end

      expect(featured.(crawler)).not_to include(hidden_topic.id)
      expect(featured.(browser)).to include(hidden_topic.id)
    end

    it "leave hidden topics and replies out of a user's summary for crawlers" do
      SiteSetting.hide_new_user_profiles = false
      author = hidden_post.user
      author.change_trust_level!(TrustLevel[1])
      hidden_topic.update!(user: author)
      visible_topic.update!(user: author)
      visible_post.update!(user: author)
      reply = Fabricate(:post, topic: hidden_topic, user: author)
      summary = ->(agent) do
        as agent, "/u/#{author.username}/summary.json"
        body = response.parsed_body
        ids = body.fetch("topics", []).map { |t| t["id"] }
        ids + body.dig("user_summary", "replies").to_a.map { |r| r["topic_id"] }
      end

      # Browser first: a summary cached for people must not reach a crawler.
      expect(summary.(browser)).to include(hidden_topic.id)
      expect(summary.(crawler)).not_to include(hidden_topic.id)
    end
  end

  describe "search and user pages" do
    it "leave hidden posts out of search for crawlers, not for people" do
      as crawler, "/search.json", params: { q: "connectors" }
      expect(response.parsed_body["posts"].map { |p| p["id"] }).not_to include(hidden_post.id)

      as browser, "/search.json", params: { q: "connectors" }
      expect(response.parsed_body["posts"].map { |p| p["id"] }).to include(hidden_post.id)
    end

    it "leave hidden posts out of a user's activity for crawlers, not for people" do
      SiteSetting.hide_new_user_profiles = false
      author = Fabricate(:user, trust_level: TrustLevel[1])
      [hidden_post, visible_post].each do |post|
        UserAction.log_action!(
          action_type: UserAction::NEW_TOPIC,
          user_id: author.id,
          acting_user_id: author.id,
          target_topic_id: post.topic_id,
          target_post_id: post.id,
        )
      end
      activity = ->(agent) do
        as agent, "/user_actions.json", params: { username: author.username, filter: "4" }
        response.parsed_body["user_actions"].map { |a| a["topic_id"] }
      end

      expect(activity.(crawler)).to eq([visible_topic.id])
      expect(activity.(browser)).to contain_exactly(hidden_topic.id, visible_topic.id)
    end
  end

  describe "user and group post feeds" do
    fab!(:author) { Fabricate(:user, trust_level: TrustLevel[1]) }

    before do
      SiteSetting.hide_new_user_profiles = false
      [hidden_post, visible_post].each { |post| post.update!(user: author) }
    end

    it "leave hidden posts out of a user's activity feed for crawlers, not for people" do
      feed_topic_ids = ->(agent) do
        as agent, "/u/#{author.username}/activity.json"
        response.parsed_body.map { |p| p["topic_id"] }
      end
      expect(feed_topic_ids.(crawler)).to eq([visible_topic.id])
      expect(feed_topic_ids.(browser)).to contain_exactly(hidden_topic.id, visible_topic.id)

      as crawler, "/u/#{author.username}/activity.rss"
      expect(response.body).not_to include("an archived answer")
      as browser, "/u/#{author.username}/activity.rss"
      expect(response.body).to include("an archived answer")
    end

    it "leave hidden posts out of a public group's posts for crawlers, not for people" do
      group = Fabricate(:group, name: "archivists", public_admission: true)
      group.add(author)
      ids = ->(agent) do
        as agent, "/g/#{group.name}/posts.json"
        response.parsed_body["posts"].map { |p| p["topic_id"] }
      end

      expect(ids.(crawler)).to eq([visible_topic.id])
      expect(ids.(browser)).to contain_exactly(hidden_topic.id, visible_topic.id)
    end
  end

  it "leaves a signed-in member's view alone, whatever their user agent" do
    sign_in(Fabricate(:user))

    as crawler, "/t/#{hidden_topic.id}.json"
    expect(response.status).to eq(200)
    as crawler, "/latest.json"
    expect(listed_topic_ids).to include(hidden_topic.id)
  end

  describe "robots.txt and the sitemap" do
    it "disallows the hidden categories' paths" do
      get "/robots.txt"
      expect(response.body).to include("Disallow: #{archive.url}/")
      expect(response.body).to include("Disallow: #{archive_child.url}/")
    end

    it "leaves hidden topics out of the sitemap" do
      SiteSetting.enable_sitemap = true
      Sitemap.regenerate_sitemaps
      sitemap_topics = Sitemap.find_by(name: "1").topics.map { |t| t[0] }
      expect(sitemap_topics).not_to include(hidden_topic.id)
      expect(sitemap_topics).to include(visible_topic.id)
    end
  end
end
