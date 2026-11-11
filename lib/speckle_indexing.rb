# frozen_string_literal: true

module ::SpeckleIndexing
  # Per-request state, set and cleared by CrawlerGate. A thread-local, not
  # CurrentAttributes: the gate runs ahead of Rails' executor, whose reset at the
  # start of each request would wipe it.
  module RequestState
    KEY = :speckle_indexing_request_state

    def self.state
      Thread.current[KEY] ||= {}
    end

    def self.active = state[:active]
    def self.active=(value)
      state[:active] = value
    end

    def self.crawler = state[:crawler]
    def self.crawler=(value)
      state[:crawler] = value
    end

    def self.hidden_category_ids = state[:hidden_category_ids]
    def self.hidden_category_ids=(value)
      state[:hidden_category_ids] = value
    end

    def self.reset
      Thread.current[KEY] = nil
    end
  end

  def self.enabled?
    SiteSetting.speckle_indexing_enabled
  end

  def self.hidden_category_ids
    return [] if !enabled?
    return resolve_hidden_category_ids if !RequestState.active

    RequestState.hidden_category_ids ||= resolve_hidden_category_ids
  end

  def self.hidden_category?(category_id)
    category_id.present? && hidden_category_ids.include?(category_id)
  end

  def self.crawler_request?
    enabled? && RequestState.crawler == true && hidden_category_ids.any?
  end

  def self.resolve_hidden_category_ids
    listed = SiteSetting.speckle_indexing_hidden_from_search_categories.split("|").map(&:to_i)
    listed.reject(&:zero?).flat_map { |id| Category.subcategory_ids(id) }.uniq
  end
end
