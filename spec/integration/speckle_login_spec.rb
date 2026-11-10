# frozen_string_literal: true

describe "Log in with Speckle" do
  let(:app_id) { "fa11c0ffee" }
  let(:server) { "https://app.speckle.systems" }
  let(:access_code) { "speckle_access_code_9z8y7x" }
  let(:token_response) { file_fixture_body("token.json") }
  let(:verified_user) { JSON.parse(file_fixture_body("active_user_verified.json")) }

  def file_fixture_body(name)
    File.read(File.join(__dir__, "..", "fixtures", "speckle", name))
  end

  def stub_token_exchange
    stub_request(:post, "#{server}/oauth/token").with(
      body: hash_including("appId" => app_id, "accessCode" => access_code),
    ).to_return(
      status: 200,
      body: token_response,
      headers: {
        "Content-Type" => "application/json",
      },
    )
  end

  def stub_active_user(payload)
    stub_request(:post, "#{server}/graphql").with(
      headers: {
        "Authorization" => "Bearer speckle_app_token_1a2b3c",
      },
    ).to_return(
      status: 200,
      body: payload.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )
  end

  # Speckle serves profile images anonymously as application/octet-stream.
  def stub_avatar_download
    stub_request(:get, "#{server}/api/v1/users/3a9c1f0e2b/profile/7f3e2d1c0b").to_return(
      status: 200,
      body: File.binread(Rails.root.join("spec/fixtures/images/logo.png")),
      headers: {
        "Content-Type" => "application/octet-stream",
      },
    )
  end

  def with_active_user(**overrides)
    payload = verified_user.deep_dup
    payload["data"]["activeUser"].merge!(overrides.stringify_keys)
    payload
  end

  def start_sign_in
    post "/auth/speckle"
    expect(response.status).to eq(302)
  end

  def finish_sign_in
    get "/auth/speckle/callback", params: { access_code: access_code }
  end

  def sign_up(username:)
    UsersController.any_instance.stubs(:honeypot_value).returns(nil)
    UsersController.any_instance.stubs(:challenge_value).returns(nil)
    post "/u.json",
         params: {
           name: "Ada Lovelace",
           username: username,
           email: "ada@example-engineering.com",
         }
  end

  def auth_provider_names
    get "/site.json"
    response.parsed_body["auth_providers"].map { |provider| provider["name"] }
  end

  before do
    SiteSetting.speckle_login_app_id = app_id
    SiteSetting.speckle_login_enabled = true
    Jobs.run_immediately!
  end

  context "when the plugin is switched off" do
    before { SiteSetting.speckle_login_enabled = false }

    it "shows no Speckle button and doesn't start a sign-in" do
      expect(auth_provider_names).not_to include("speckle")

      post "/auth/speckle"
      expect(response.location.to_s).not_to include("/authn/verify/")
    end
  end

  it "can't be switched on without the Speckle app id" do
    SiteSetting.speckle_login_enabled = false
    SiteSetting.speckle_login_app_id = ""

    expect { SiteSetting.speckle_login_enabled = true }.to raise_error(Discourse::InvalidParameters)
  end

  it "shows the Speckle button when switched on" do
    expect(auth_provider_names).to include("speckle")
  end

  it "sends the browser to app.speckle.systems with an S256 challenge for this session's verifier" do
    start_sign_in

    verifier = session["speckle_login.pkce_verifier"]
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    expect(response.location).to eq(
      "#{server}/authn/verify/#{app_id}/#{challenge}?code_challenge_method=S256",
    )
  end

  context "with a verified Speckle user and no forum account" do
    before do
      stub_token_exchange
      stub_active_user(verified_user)
      stub_avatar_download
    end

    it "exchanges the code with this session's verifier through the PKCE endpoint only" do
      start_sign_in
      verifier = session["speckle_login.pkce_verifier"]

      finish_sign_in

      expect(
        a_request(:post, "#{server}/oauth/token").with(
          body: { appId: app_id, accessCode: access_code, codeVerifier: verifier }.to_json,
        ),
      ).to have_been_made.once
      expect(a_request(:post, "#{server}/auth/token")).not_to have_been_made
    end

    it "pre-fills the create-account form with name, email and a suggested username" do
      start_sign_in
      finish_sign_in

      expect(response.status).to eq(302)
      data = JSON.parse(cookies[:authentication_data])
      expect(data["email"]).to eq("ada@example-engineering.com")
      expect(data["email_valid"]).to eq(true)
      expect(data["name"]).to eq("Ada Lovelace")
      expect(data["username"]).to be_present
      expect(data["auth_provider"]).to eq("speckle")
    end

    it "creates an active Basic User account linked to the Speckle user, with no activation email" do
      start_sign_in
      finish_sign_in

      expect { sign_up(username: "ada_l") }.not_to change { ActionMailer::Base.deliveries.size }
      expect(response.status).to eq(200)

      user = User.find_by(username: "ada_l")
      expect(user.active).to eq(true)
      expect(user.trust_level).to eq(TrustLevel[1])
      expect(user.name).to eq("Ada Lovelace")
      expect(user.uploaded_avatar).to be_present
      expect(
        UserAssociatedAccount.find_by(provider_name: "speckle", provider_uid: "3a9c1f0e2b").user,
      ).to eq(user)
    end
  end

  context "with an unverified Speckle user" do
    before do
      stub_token_exchange
      stub_active_user(with_active_user(verified: false))
    end

    it "creates a New User account that still has to activate by email" do
      start_sign_in
      finish_sign_in
      expect(JSON.parse(cookies[:authentication_data])["email_valid"]).to eq(false)

      sign_up(username: "ada_unverified")

      user = User.find_by(username: "ada_unverified")
      expect(user.active).to eq(false)
      expect(user.trust_level).to eq(TrustLevel[0])
      expect(user.email_tokens.where(confirmed: false)).to exist
    end
  end

  context "when a forum account already uses the email" do
    fab!(:existing) { Fabricate(:user, email: "ada@example-engineering.com") }

    before do
      stub_token_exchange
      stub_active_user(verified_user)
    end

    it "doesn't link or sign in to that account" do
      start_sign_in
      finish_sign_in

      expect(session[:current_user_id]).to be_nil
      expect(
        UserAssociatedAccount.where(provider_name: "speckle", user_id: existing.id),
      ).not_to exist

      sign_up(username: "ada_duplicate")
      expect(User.find_by(username: "ada_duplicate")).to be_nil
    end
  end

  context "with a forged or replayed callback" do
    before do
      stub_token_exchange
      stub_active_user(verified_user)
    end

    it "rejects a callback that this session didn't start, without contacting Speckle" do
      finish_sign_in

      expect(response.location).to include("/auth/failure")
      expect(a_request(:post, "#{server}/oauth/token")).not_to have_been_made
    end

    it "rejects a second callback that reuses the verifier" do
      start_sign_in
      finish_sign_in
      finish_sign_in

      expect(response.location).to include("/auth/failure")
      expect(a_request(:post, "#{server}/oauth/token")).to have_been_made.once
    end
  end

  it "fails the sign-in when the person declines on Speckle" do
    start_sign_in
    get "/auth/speckle/callback", params: { denied: "true" }

    expect(response.location).to include("/auth/failure")
  end

  describe "avatars" do
    before { stub_token_exchange }

    it "passes a Speckle avatar URL on for Discourse to download" do
      stub_active_user(verified_user)
      start_sign_in
      finish_sign_in

      association = UserAssociatedAccount.find_by(provider_uid: "3a9c1f0e2b")
      expect(association.info["image"]).to eq(
        "https://app.speckle.systems/api/v1/users/3a9c1f0e2b/profile/7f3e2d1c0b",
      )
    end

    it "skips a base64 data: avatar" do
      stub_active_user(with_active_user(avatar: "data:image/png;base64,iVBORw0KGgo="))
      start_sign_in
      finish_sign_in

      association = UserAssociatedAccount.find_by(provider_uid: "3a9c1f0e2b")
      expect(association.info).not_to have_key("image")
    end
  end
end
