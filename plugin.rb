# frozen_string_literal: true

# name: speckle-community-plugin
# about: Speckle's own features for the Speckle community forum
# version: 0.1.0
# authors: Speckle
# url: https://github.com/specklesystems/speckle-community-plugin

register_asset "stylesheets/speckle-login.scss"

require_relative "lib/omniauth/strategies/speckle"
require_relative "lib/auth/speckle_authenticator"

auth_provider authenticator: Auth::SpeckleAuthenticator.new, icon: "speckle-logo"
