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

  # Admin and moderator accounts never link by email; staff link from their own
  # preferences after a password login, on an account without forum 2FA
  # (ADR-0001).
  def find_user_by_email(auth_token)
    user = super
    user unless user&.staff?
  end

  def after_authenticate(auth_token, existing_account: nil)
    result = super
    return stop_for_unlinked_staff(result, auth_token) if unlinked_staff?(result, auth_token)

    raise_to_basic_user(result.user) if result.user && primary_email_verified?(auth_token)
    result
  end

  # after_create_account gets the session-restored result, not the OmniAuth hash,
  # so email_valid is the verified signal that survives to account creation.
  def after_create_account(user, auth_result)
    super
    raise_to_basic_user(user) if auth_result.email_valid
  end

  private

  # Without this, staff land on a sign-up form that can never succeed: their
  # email is taken and they're never linked by email (ADR-0001, ENG-12111).
  # The message never says "staff", yet showing it still hints at a staff
  # account: an accepted disclosure, limited to emails Speckle marks verified
  # (ADR-0001).
  def unlinked_staff?(result, auth_token)
    return false if result.user || !primary_email_verified?(auth_token)

    email = auth_token.dig(:info, :email)
    email.present? && !!User.find_by_email(email)&.staff?
  end

  def stop_for_unlinked_staff(result, auth_token)
    result.failed = true
    result.failed_reason =
      I18n.t(
        "speckle_login.staff_must_connect",
        email: cloudflare_safe_email(auth_token.dig(:info, :email)),
        connect_url: "#{Discourse.base_path}/my/preferences/account",
        reset_url: "#{Discourse.base_path}/password-reset",
      )
    result
  end

  # This message renders on core's server-side failure page, where Cloudflare's
  # email obfuscation swaps any address for "[email protected]" and its decoder
  # doesn't run, so the member never learns which email we mean. An @ in its own
  # tag isn't an address to Cloudflare, and the page still reads normally
  # (ENG-12111).
  def cloudflare_safe_email(email)
    email.to_s.split("@", -1).map { |part| ERB::Util.html_escape(part) }.join("<span>@</span>")
  end

  # A verified Speckle email earns at least TL1, but a moderator's decision wins:
  # TrustLevelGranter only raises, yet ignores locks and silencing (spec
  # requirement 7, ADR-0001). Staged users aren't registered yet; Discourse
  # drops them after this hook runs, and sign-up grants the level instead.
  def raise_to_basic_user(user)
    if user.manual_locked_trust_level.present? || user.silenced? || user.suspended? || user.staged?
      return
    end

    TrustLevelGranter.grant(TrustLevel[1], user)
  end
end
