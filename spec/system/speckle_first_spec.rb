# frozen_string_literal: true

describe "Speckle-first login and sign-up" do
  include OmniauthHelpers

  let(:login_page) { PageObjects::Pages::Login.new }
  let(:signup_page) { PageObjects::Pages::Signup.new }

  # Shaped like the strategy's own uid/info/extra mapping of the real
  # activeUser response, so the browser sees what production sends.
  def mock_speckle_auth
    raw =
      JSON.parse(
        File.read(File.expand_path("../fixtures/speckle/active_user_verified.json", __dir__)),
      ).dig("data", "activeUser")
    OmniAuth.config.mock_auth[:speckle] = OmniAuth::AuthHash.new(
      provider: "speckle",
      uid: raw["id"],
      info: {
        email: raw["email"],
        name: raw["name"],
        image: raw["avatar"],
      },
      extra: {
        raw_info: raw,
      },
    )
    Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:speckle]
  end

  before do
    enable_current_plugin
    SiteSetting.speckle_login_enabled = true
    OmniAuth.config.test_mode = true
  end

  after { reset_omniauth_config(:speckle) }

  it "leaves the login page as it is without the link's parameter" do
    visit "/login"

    expect(page).to have_css("#login-account-name")
    expect(page).to have_no_css(".speckle-first")
  end

  it "leads with Speckle, and brings back the usual page on request" do
    visit "/login?with=speckle"

    expect(page).to have_button("Continue with Speckle")
    expect(page).to have_no_css("#login-account-name", visible: :visible)

    click_button "Other ways to log in"

    expect(page).to have_css("#login-account-name", visible: :visible)
    expect(page).to have_no_css(".speckle-first")
    expect(page).to have_current_path("/login")
  end

  it "never keeps an off-site destination from the link" do
    visit "/login?with=speckle&origin=#{CGI.escape("/\\evil.example")}"

    expect(page).to have_css(".speckle-first")
    expect(page.evaluate_script("document.cookie")).not_to include("destination_url")
  end

  it "leaves the rest of the page at full width around the panel" do
    visit "/signup?with=speckle"

    expect(page).to have_button("Continue with Speckle")
    expect(page.evaluate_script("document.body.offsetWidth >= window.innerWidth - 20")).to eq(true)
  end

  it "signs an existing member in and lands them where the link pointed" do
    Fabricate(:user, email: "ada@example-engineering.com")
    mock_speckle_auth

    visit "/login?with=speckle&origin=/about"
    click_button "Continue with Speckle"

    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(page).to have_current_path("/about")
  end

  it "takes someone new to the sign-up form and lands them where the link pointed" do
    mock_speckle_auth

    visit "/signup?with=speckle&origin=/about"
    click_button "Continue with Speckle"

    expect(signup_page).to be_open
    expect(page).to have_no_css(".speckle-first")
    expect(page).to have_content("No forum account uses ada@example-engineering.com")
    expect(signup_page).to have_valid_username
    expect(signup_page).to have_valid_email

    signup_page.click_create_account

    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(page).to have_current_path("/about")
  end

  it "lets a member whose forum account uses another email connect Speckle instead" do
    user = Fabricate(:user, email: "ada@personal.example.com", password: "supersecurepassword")
    user.activate
    mock_speckle_auth

    visit "/signup?with=speckle"
    click_button "Continue with Speckle"
    find(".create-account-associate-link a").click
    login_page.fill(username: user.username, password: "supersecurepassword").click_login
    expect(page).to have_css(".d-modal.--animating", count: 0)
    find(".d-modal .btn-primary", text: "Connect").click

    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(UserAssociatedAccount.exists?(provider_name: "speckle", user_id: user.id)).to eq(true)
  end

  it "keeps the link's destination for the other ways to log in" do
    user = Fabricate(:user, password: "supersecurepassword").tap(&:activate)

    visit "/login?with=speckle&origin=/about"
    click_button "Other ways to log in"
    login_page.fill(username: user.username, password: "supersecurepassword").click_login

    expect(page).to have_css(".header-dropdown-toggle.current-user")
    expect(page).to have_current_path("/about")
  end
end
