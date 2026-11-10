# frozen_string_literal: true

module OmniAuth
  module Strategies
    # Speckle's app auth isn't standard OAuth2 (access_code, JSON token body, no
    # state), so this is a plain strategy rather than an omniauth-oauth2 subclass.
    class Speckle
      include OmniAuth::Strategy

      VERIFIER_SESSION_KEY = "speckle_login.pkce_verifier"
      ACTIVE_USER_QUERY = "query { activeUser { id email verified name avatar } }"

      option :name, "speckle"
      option :app_id, nil
      option :server_url, nil
      option :frontend_url, nil

      uid { raw_info["id"] }

      info { { email: raw_info["email"], name: raw_info["name"], image: avatar_url }.compact }

      extra { { raw_info: raw_info } }

      def request_phase
        verifier = SecureRandom.urlsafe_base64(64)
        session[VERIFIER_SESSION_KEY] = verifier
        redirect authorize_url(verifier)
      end

      def callback_phase
        # Speckle passes back no state, so the single-use verifier in this session
        # is what rejects forged callbacks (ADR-0002).
        verifier = session.delete(VERIFIER_SESSION_KEY)
        return fail!(:access_denied) if request.params["denied"].present?
        return fail!(:csrf_detected) if verifier.blank?

        access_code = request.params["access_code"]
        return fail!(:invalid_credentials) if access_code.blank?

        token = exchange_code(access_code, verifier)
        return fail!(:invalid_credentials) if token.blank?

        @raw_info = fetch_active_user(token)
        return fail!(:invalid_credentials) if @raw_info.blank? || @raw_info["id"].blank?

        super
      rescue Faraday::Error, JSON::ParserError => e
        fail!(:service_unavailable, e)
      end

      def raw_info
        @raw_info || {}
      end

      private

      def authorize_url(verifier)
        challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
        app_id = ERB::Util.url_encode(options.app_id.to_s)
        "#{frontend_url}/authn/verify/#{app_id}/#{challenge}?code_challenge_method=S256"
      end

      def exchange_code(access_code, verifier)
        body = { appId: options.app_id, accessCode: access_code, codeVerifier: verifier }
        post_json("/oauth/token", body)&.dig("token")
      end

      def fetch_active_user(token)
        body = post_json("/graphql", { query: ACTIVE_USER_QUERY }, token: token)
        return nil if body.nil? || body["errors"].present?

        body.dig("data", "activeUser")
      end

      def post_json(path, body, token: nil)
        headers = { "Content-Type" => "application/json", "Accept" => "application/json" }
        headers["Authorization"] = "Bearer #{token}" if token
        response = http.post("#{server_url}#{path}", body.to_json, headers)
        return nil unless response.success?

        parsed = JSON.parse(response.body)
        parsed if parsed.is_a?(Hash)
      end

      # Older Speckle servers can still hold base64 data: avatars, which Discourse
      # can't download.
      def avatar_url
        url = raw_info["avatar"]
        url if url.is_a?(String) && url.match?(%r{\Ahttps?://}i)
      end

      def server_url
        options.server_url.to_s.chomp("/")
      end

      def frontend_url
        options.frontend_url.presence&.chomp("/") || server_url
      end

      # Two calls in a row have to fail cleanly well inside Discourse's 30s
      # worker timeout, or a slow Speckle kills the worker instead.
      def http
        Faraday.new(request: { open_timeout: 2, timeout: 5 })
      end
    end
  end
end
