# frozen_string_literal: true

# name: speckle-community-auth-plugin
# about: Log in to the Speckle community forum with a Speckle account
# version: 0.1.0
# authors: Speckle
# url: https://github.com/specklesystems/speckle-community-auth-plugin

enabled_site_setting :speckle_login_enabled

register_asset "stylesheets/speckle-login.scss"

require_relative "lib/omniauth/strategies/speckle"
require_relative "lib/auth/speckle_authenticator"

auth_provider authenticator: Auth::SpeckleAuthenticator.new, icon: "speckle-logo"
