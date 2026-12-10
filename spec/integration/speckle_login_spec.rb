# frozen_string_literal: true

describe "Log in with Speckle" do
  let(:app_id) { "spklforum" }
  let(:server) { "https://app.speckle.systems" }
  let(:access_code) { "speckle_access_code_9z8y7x" }
  let(:token_response) { fixture("token.json") }
  let(:verified_user) { fixture("active_user_verified.json") }
  let(:speckle_user) { verified_user.dig("data", "activeUser") }

  def fixture(name)
    JSON.parse(File.read(File.join(__dir__, "..", "fixtures", "speckle", name)))
  end

  def json_response(body, status: 200)
    { status: status, body: body.to_json, headers: { "Content-Type" => "application/json" } }
  end

  def stub_token_exchange(**response)
    stub_request(:post, "#{server}/oauth/token").to_return(
      response.presence || json_response(token_response),
    )
  end

  def stub_active_user(payload)
    stub_request(:post, "#{server}/graphql").with(
      headers: {
        "Authorization" => "Bearer #{token_response["token"]}",
      },
    ).to_return(json_response(payload))
  end

  # Speckle serves profile images anonymously as application/octet-stream.
  def stub_avatar_download
    stub_request(:get, speckle_user["avatar"]).to_return(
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
  end

  def finish_sign_in(params = { access_code: access_code })
    get "/auth/speckle/callback", params: params
  end

  def sign_up(username:)
    UsersController.any_instance.stubs(:honeypot_value).returns(nil)
    UsersController.any_instance.stubs(:challenge_value).returns(nil)
    post "/u.json",
         params: {
           name: speckle_user["name"],
           username: username,
           email: speckle_user["email"],
         }
  end

  def auth_provider_names
    get "/site.json"
    response.parsed_body["auth_providers"].map { |provider| provider["name"] }
  end

  # Logging out with DELETE /session leaves the auth cookie in a request spec, so a
  # follow-up sign-in would pass without the plugin doing anything; reset! doesn't.
  def open_new_browser
    reset!
  end

  def challenge_for(verifier)
    Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
  end

  def expect_sign_in_failure
    expect(response.location).to include("/auth/failure")
  end

  before do
    SiteSetting.speckle_login_enabled = true
    Jobs.run_immediately!
  end

  context "when Speckle login is switched off" do
    before { SiteSetting.speckle_login_enabled = false }

    it "shows no Speckle button and doesn't start a sign-in" do
      expect(auth_provider_names).not_to include("speckle")

      post "/auth/speckle"
      expect(response.location.to_s).not_to include("/authn/verify/")
    end
  end

  it "can't be switched on once the app id has been blanked from the console" do
    SiteSetting.speckle_login_enabled = false
    SiteSetting.speckle_login_app_id = ""

    expect { SiteSetting.speckle_login_enabled = true }.to raise_error(Discourse::InvalidParameters)
  end

  it "shows the Speckle button, with the Speckle logo, when switched on" do
    expect(auth_provider_names).to include("speckle")

    provider = response.parsed_body["auth_providers"].find { |p| p["name"] == "speckle" }
    expect(provider["icon_override"]).to eq("speckle-logo")
    expect(SvgSprite.bundle).to include('id="speckle-logo"')
  end

  it "doesn't let an admin repoint sign-in at another app" do
    sign_in(Fabricate(:admin))

    put "/admin/site_settings/speckle_login_app_id.json",
        params: {
          speckle_login_app_id: "fa11c0ffee",
        }

    expect(response.status).not_to eq(200)
    expect(SiteSetting.speckle_login_app_id).to eq("spklforum")
  end

  it "sends the browser to the Speckle web app when it's served from another host" do
    SiteSetting.speckle_login_frontend_url = "http://localhost:8081/"

    start_sign_in

    expect(response.location).to start_with("http://localhost:8081/authn/verify/#{app_id}/")
  end

  context "with a verified Speckle user and no forum account" do
    before do
      stub_token_exchange
      stub_active_user(verified_user)
      stub_avatar_download
    end

    it "proves the sign-in with the verifier behind its S256 challenge, through the PKCE endpoint only" do
      start_sign_in
      redirect = URI(response.location)
      _, _, _, redirect_app_id, challenge = redirect.path.split("/")

      finish_sign_in

      expect(redirect.host).to eq("app.speckle.systems")
      expect(redirect_app_id).to eq(app_id)
      expect(redirect.query).to eq("code_challenge_method=S256")
      expect(
        a_request(:post, "#{server}/oauth/token").with do |request|
          body = JSON.parse(request.body)
          body["appId"] == app_id && body["accessCode"] == access_code &&
            challenge_for(body["codeVerifier"]) == challenge
        end,
      ).to have_been_made.once
      expect(a_request(:post, "#{server}/auth/token")).not_to have_been_made
    end

    it "pre-fills the create-account form with name, email and a suggested username" do
      start_sign_in
      finish_sign_in

      data = JSON.parse(cookies[:authentication_data])
      expect(data["email"]).to eq(speckle_user["email"])
      expect(data["email_valid"]).to eq(true)
      expect(data["name"]).to eq(speckle_user["name"])
      expect(data["username"]).to be_present
      expect(data["auth_provider"]).to eq("speckle")
    end

    it "creates an active Basic User account with the Speckle avatar, and sends no activation email" do
      start_sign_in
      finish_sign_in

      expect { sign_up(username: "ada_l") }.not_to change { ActionMailer::Base.deliveries.size }
      expect(response.status).to eq(200)

      user = User.find_by(username: "ada_l")
      expect(user.active).to eq(true)
      expect(user.trust_level).to eq(TrustLevel[1])
      expect(user.name).to eq(speckle_user["name"])
      expect(user.uploaded_avatar).to be_present
    end

    it "signs the new account straight back in on its next Speckle sign-in" do
      start_sign_in
      finish_sign_in
      sign_up(username: "ada_l")
      open_new_browser

      start_sign_in
      finish_sign_in

      expect(session[:current_user_id]).to eq(User.find_by(username: "ada_l").id)
    end
  end

  it "doesn't take a base64 data: avatar" do
    stub_token_exchange
    stub_active_user(with_active_user(avatar: "data:image/png;base64,iVBORw0KGgo="))
    start_sign_in
    finish_sign_in

    sign_up(username: "ada_l")

    expect(User.find_by(username: "ada_l").uploaded_avatar).to be_nil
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

    context "with a verified Speckle email" do
      before do
        stub_token_exchange
        stub_active_user(verified_user)
        stub_avatar_download
      end

      it "signs in to that account on the first Speckle sign-in" do
        start_sign_in
        finish_sign_in

        expect(session[:current_user_id]).to eq(existing.id)
      end

      it "keeps signing in to that account after both emails change" do
        start_sign_in
        finish_sign_in
        open_new_browser

        stub_active_user(with_active_user(email: "ada.lovelace@example-engineering.com"))
        existing.primary_email.update!(email: "ada@forum-only.example.com")
        start_sign_in
        finish_sign_in

        expect(session[:current_user_id]).to eq(existing.id)
      end

      it "matches a confirmed secondary forum email too" do
        other = Fabricate(:user, email: "ada.personal@example.com")
        Fabricate(:secondary_email, user: other, email: "ada.secondary@example-engineering.com")
        stub_active_user(with_active_user(email: "ada.secondary@example-engineering.com"))

        start_sign_in
        finish_sign_in

        expect(session[:current_user_id]).to eq(other.id)
      end
    end

    %i[admin moderator].each do |role|
      context "when that account is #{role == :admin ? "an admin" : "a moderator"}" do
        before do
          existing.update!(role => true)
          stub_token_exchange
          stub_active_user(verified_user)
          stub_avatar_download
        end

        it "doesn't sign in to it from a verified Speckle email, or let a second account take the email" do
          start_sign_in
          finish_sign_in
          expect(session[:current_user_id]).to be_nil

          sign_up(username: "ada_duplicate")
          expect(User.find_by(username: "ada_duplicate")).to be_nil
        end

        it "explains how to connect Speckle instead of offering a sign-up form" do
          start_sign_in
          finish_sign_in

          expect(session[:current_user_id]).to be_nil
          expect(cookies[:authentication_data]).to be_blank
          expect(response.body).to include("already has a forum account")
          expect(response.body).to include('href="/my/preferences/account"')
          expect(response.body).to include('href="/password-reset"')
          expect(response.body).not_to match(/staff/i)
        end

        it "names the secondary email when that's the one Speckle verified" do
          Fabricate(
            :secondary_email,
            user: existing,
            email: "ada.secondary@example-engineering.com",
          )
          stub_active_user(with_active_user(email: "ada.secondary@example-engineering.com"))

          start_sign_in
          finish_sign_in

          expect(Nokogiri.HTML5(response.body).text).to include(
            "ada.secondary@example-engineering.com already has a forum account",
          )
          expect(response.body).not_to include("ada.secondary@example-engineering.com")
        end

        it "doesn't explain the account when Speckle hasn't verified the email" do
          stub_active_user(with_active_user(verified: false))

          start_sign_in
          finish_sign_in

          expect(response.body).not_to include("already has a forum account")
          expect(JSON.parse(cookies[:authentication_data])["email_valid"]).to eq(false)
        end

        it "links Speckle once its owner connects it from their preferences" do
          sign_in(existing)
          post "/auth/speckle?reconnect=true"
          finish_sign_in

          confirmation = URI.parse(response.redirect_url).path
          get "#{confirmation}.json"
          expect(response.parsed_body["provider_name"]).to eq("speckle")
          post "#{confirmation}.json"
          open_new_browser

          start_sign_in
          finish_sign_in
          expect(session[:current_user_id]).to eq(existing.id)
        end
      end
    end

    context "with an unverified Speckle email" do
      before do
        SiteSetting.hide_email_address_taken = true
        stub_token_exchange
        stub_active_user(with_active_user(verified: false))
      end

      it "doesn't sign in, reports sign-up as a success without creating the account, and emails the owner" do
        start_sign_in
        finish_sign_in
        expect(session[:current_user_id]).to be_nil

        expect { sign_up(username: "ada_duplicate") }.to change {
          ActionMailer::Base.deliveries.count { |mail| mail.to == [existing.email] }
        }.by(1)
        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(true)
        expect(User.find_by(username: "ada_duplicate")).to be_nil
      end
    end
  end

  context "when someone connects Speckle from their own preferences" do
    fab!(:member) do
      Fabricate(:user, email: "ada.personal@example.com", password: "a-long-forum-password")
    end

    before do
      stub_token_exchange
      stub_avatar_download
    end

    def connect_speckle(as:, speckle_user:)
      stub_active_user(speckle_user)
      sign_in(as)
      post "/auth/speckle?reconnect=true"
      finish_sign_in
      post "#{URI.parse(response.redirect_url).path}.json"
      open_new_browser
    end

    def sign_in_with_speckle_as(speckle_user)
      stub_active_user(speckle_user)
      start_sign_in
      finish_sign_in
    end

    it "links their Speckle account even though the emails differ, and signs them in with it after" do
      connect_speckle(as: member, speckle_user: verified_user)

      sign_in_with_speckle_as(verified_user)

      expect(session[:current_user_id]).to eq(member.id)
    end

    it "stops signing them in once they disconnect it" do
      connect_speckle(as: member, speckle_user: verified_user)
      sign_in(member)
      post "/u/#{member.username}/preferences/revoke-account.json",
           params: {
             provider_name: "speckle",
           }
      expect(response.status).to eq(200)
      open_new_browser

      sign_in_with_speckle_as(verified_user)

      expect(session[:current_user_id]).to be_nil
    end

    it "replaces the link when they connect a different Speckle account" do
      other_speckle = with_active_user(id: "7b7b7b7b7b", email: "ada@other-workspace.com")
      connect_speckle(as: member, speckle_user: verified_user)
      connect_speckle(as: member, speckle_user: other_speckle)

      sign_in_with_speckle_as(other_speckle)
      expect(session[:current_user_id]).to eq(member.id)
      open_new_browser

      sign_in_with_speckle_as(verified_user)
      expect(session[:current_user_id]).to be_nil
    end
  end

  describe "Basic User on every Speckle sign-in" do
    fab!(:member) do
      Fabricate(:user, email: "ada@example-engineering.com", trust_level: TrustLevel[0])
    end

    before do
      stub_token_exchange
      stub_active_user(verified_user)
      stub_avatar_download
    end

    def sign_in_with_speckle
      start_sign_in
      finish_sign_in
    end

    it "raises a New User to Basic User when they sign in with a verified Speckle email" do
      sign_in_with_speckle

      expect(member.reload.trust_level).to eq(TrustLevel[1])
    end

    it "raises someone who joined unverified once they sign in again after verifying on Speckle" do
      member.destroy!
      stub_active_user(with_active_user(verified: false))
      sign_in_with_speckle
      sign_up(username: "ada_later")
      joined = User.find_by(username: "ada_later")
      expect(joined.trust_level).to eq(TrustLevel[0])

      open_new_browser
      stub_active_user(verified_user)
      sign_in_with_speckle

      expect(joined.reload.trust_level).to eq(TrustLevel[1])
    end

    it "never lowers someone above Basic User" do
      member.change_trust_level!(TrustLevel[3])

      sign_in_with_speckle

      expect(member.reload.trust_level).to eq(TrustLevel[3])
    end

    it "leaves a trust level a moderator has locked" do
      member.update!(manual_locked_trust_level: TrustLevel[0])

      sign_in_with_speckle

      expect(member.reload.trust_level).to eq(TrustLevel[0])
    end

    it "leaves a silenced user where they are" do
      member.update!(silenced_till: 1.week.from_now)

      sign_in_with_speckle

      expect(member.reload.trust_level).to eq(TrustLevel[0])
    end

    it "leaves a suspended user where they are" do
      member.update!(suspended_till: 1.week.from_now, suspended_at: Time.zone.now)

      sign_in_with_speckle

      expect(member.reload.trust_level).to eq(TrustLevel[0])
    end

    it "raises someone who connects a verified Speckle account from their preferences" do
      member.primary_email.update!(email: "ada.personal@example.com")
      sign_in(member)
      post "/auth/speckle?reconnect=true"
      finish_sign_in
      post "#{URI.parse(response.redirect_url).path}.json"

      expect(member.reload.trust_level).to eq(TrustLevel[1])
    end

    it "leaves a staged user for sign-up to handle" do
      member.update!(staged: true)

      sign_in_with_speckle

      expect(member.reload.trust_level).to eq(TrustLevel[0])
    end

    it "doesn't lock the level it grants, so normal promotion carries on" do
      sign_in_with_speckle

      expect(member.reload.manual_locked_trust_level).to be_nil
    end
  end

  context "with a forged or replayed callback" do
    before do
      stub_token_exchange
      stub_active_user(verified_user)
    end

    it "rejects a callback that this session didn't start, without contacting Speckle" do
      finish_sign_in

      expect_sign_in_failure
      expect(a_request(:post, "#{server}/oauth/token")).not_to have_been_made
    end

    it "rejects a second callback that reuses the verifier" do
      start_sign_in
      finish_sign_in
      finish_sign_in

      expect_sign_in_failure
      expect(a_request(:post, "#{server}/oauth/token")).to have_been_made.once
    end
  end

  describe "when Speckle doesn't complete the sign-in" do
    it "fails when the person declines on Speckle" do
      start_sign_in
      finish_sign_in(denied: "true")

      expect_sign_in_failure
    end

    it "fails when the callback carries no access code" do
      start_sign_in
      finish_sign_in({})

      expect_sign_in_failure
    end

    it "fails when Speckle refuses the code for this session's verifier" do
      stub_token_exchange(**json_response({ err: "Invalid request" }, status: 401))
      start_sign_in
      finish_sign_in

      expect_sign_in_failure
      expect(a_request(:post, "#{server}/graphql")).not_to have_been_made
    end

    it "fails when Speckle can't be reached" do
      stub_request(:post, "#{server}/oauth/token").to_timeout
      start_sign_in
      finish_sign_in

      expect_sign_in_failure
    end

    it "fails when the profile query returns errors" do
      stub_token_exchange
      stub_active_user({ errors: [{ message: "Your auth token can't access this" }], data: nil })
      start_sign_in
      finish_sign_in

      expect_sign_in_failure
    end

    it "fails when there is no active user behind the token" do
      stub_token_exchange
      stub_active_user({ data: { activeUser: nil } })
      start_sign_in
      finish_sign_in

      expect_sign_in_failure
    end
  end
end
