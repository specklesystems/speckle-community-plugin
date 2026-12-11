# frozen_string_literal: true

# name: speckle-community-plugin
# about: Speckle's own features for the Speckle community forum
# version: 0.2.4
# authors: Speckle
# url: https://github.com/specklesystems/speckle-community-plugin

register_asset "stylesheets/speckle-login.scss"

require_relative "lib/omniauth/strategies/speckle"
require_relative "lib/auth/speckle_authenticator"
require_relative "lib/speckle_indexing"
require_relative "lib/speckle_indexing/crawler_gate"
require_relative "lib/speckle_indexing/extensions"

# Plugins load before core's initializers, so unshift lands this after the
# multisite selector and before the anonymous page cache (ADR-0001).
Rails.configuration.middleware.unshift SpeckleIndexing::CrawlerGate

auth_provider authenticator: Auth::SpeckleAuthenticator.new, icon: "speckle-logo"

after_initialize do
  reloadable_patch do
    Post.singleton_class.prepend(SpeckleIndexing::PublicPostsExtension)
    Guardian.prepend(SpeckleIndexing::GuardianExtension)
    Search.prepend(SpeckleIndexing::SearchExtension)
    Topic.singleton_class.prepend(SpeckleIndexing::TopicSecuredExtension)
    CategoryList.prepend(SpeckleIndexing::CategoryListExtension)
    UsersController.prepend(SpeckleIndexing::UsersControllerExtension)
  end

  register_modifier(:user_action_stream_builder) do |builder|
    next builder if !SpeckleIndexing.crawler_request?

    builder.where(
      "t.category_id IS NULL OR t.category_id NOT IN (:speckle_hidden_category_ids)",
      speckle_hidden_category_ids: SpeckleIndexing.hidden_category_ids,
    )
  end

  # create_list runs for every topic list (latest, top, hot, suggested, user
  # and group topics), so one modifier covers them all.
  register_modifier(:topic_query_create_list_topics) do |topics, _options, _query|
    next topics if !SpeckleIndexing.crawler_request?

    topics.where.not(category_id: SpeckleIndexing.hidden_category_ids)
  end

  register_modifier(:topic_noindex) do |noindex, topic|
    noindex || SpeckleIndexing.hidden_category?(topic.category_id)
  end

  register_modifier(:category_noindex) do |noindex, category|
    noindex || SpeckleIndexing.hidden_category?(category.id)
  end

  register_modifier(:sitemap_topics_query) do |topics|
    hidden = SpeckleIndexing.hidden_category_ids
    hidden.any? ? topics.where.not(category_id: hidden) : topics
  end

  on(:robots_info) do |robots_info|
    paths = Category.where(id: SpeckleIndexing.hidden_category_ids).map { |c| "#{c.url}/" }
    robots_info[:agents].each { |agent| agent[:disallow].concat(paths) } if paths.any?
  end
end
