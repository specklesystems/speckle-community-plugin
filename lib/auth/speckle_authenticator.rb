# frozen_string_literal: true

class Auth::SpeckleAuthenticator < ::Auth::ManagedAuthenticator
  def name
    "speckle"
  end

  def enable_setting
    :speckle_login_enabled
  end

  def required_settings
    %i[speckle_login_app_id]
  end

  def register_middleware(omniauth)
    omniauth.provider :speckle,
                      setup:
                        lambda { |env|
                          strategy = env["omniauth.strategy"]
                          strategy.options[:app_id] = SiteSetting.speckle_login_app_id
                          strategy.options[:server_url] = SiteSetting.speckle_login_server_url
                          strategy.options[:frontend_url] = SiteSetting.speckle_login_frontend_url
                        }
  end

  def primary_email_verified?(auth_token)
    auth_token.dig(:extra, :raw_info, :verified) == true
  end

  # Email matching would also link admin and moderator accounts; ADR-0001 rules
  # that out, so it stays off while there is no staff guard.
  def match_by_email
    false
  end

  # after_create_account gets the session-restored result, not the OmniAuth hash,
  # so email_valid is the verified signal that survives to account creation.
  def after_create_account(user, auth_result)
    super
    TrustLevelGranter.grant(TrustLevel[1], user) if auth_result.email_valid
  end
end
