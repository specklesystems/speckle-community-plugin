# frozen_string_literal: true

module ::SpeckleIndexing
  # These surfaces build their queries without a plugin hook.
  # Post.public_posts is the base of the site and user post feeds.
  module PublicPostsExtension
    def public_posts(...)
      posts = super
      return posts if !SpeckleIndexing.crawler_request?

      posts.where.not(topics: { category_id: SpeckleIndexing.hidden_category_ids })
    end
  end

  # Group posts filter through this rather than Topic.secured.
  module GuardianExtension
    def filter_allowed_categories(records, category_id_column: "topics.category_id")
      allowed = super
      return allowed if !SpeckleIndexing.crawler_request?

      allowed.where(
        "#{category_id_column} IS NULL OR #{category_id_column} NOT IN (?)",
        SpeckleIndexing.hidden_category_ids,
      )
    end
  end

  module SearchExtension
    def posts_scope(...)
      posts = super
      return posts if !SpeckleIndexing.crawler_request?

      posts.where.not(
        topic_id: Topic.where(category_id: SpeckleIndexing.hidden_category_ids).select(:id),
      )
    end
  end

  # Topic.secured is core's "topics this viewer may see"; user summaries and other
  # surfaces filter through it.
  module TopicSecuredExtension
    def secured(...)
      topics = super
      return topics if !SpeckleIndexing.crawler_request?

      topics.where.not(category_id: SpeckleIndexing.hidden_category_ids)
    end
  end

  module CategoryListExtension
    private

    def find_relevant_topics
      super
      return if !SpeckleIndexing.crawler_request?

      hidden = SpeckleIndexing.hidden_category_ids
      categories.each do |category|
        next if category.displayable_topics.blank?

        category.displayable_topics =
          category.displayable_topics.reject { |t| hidden.include?(t.category_id) }
      end
    end
  end

  # The user summary is cached for an hour per viewer, not per crawler, so without
  # this a crawler could be served a person's unfiltered summary.
  module UsersControllerExtension
    private

    def summary_cache_key(...)
      SpeckleIndexing.crawler_request? ? "#{super}:speckle-crawler" : super
    end
  end
end
