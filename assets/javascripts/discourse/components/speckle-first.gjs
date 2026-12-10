import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import bodyClass from "discourse/helpers/body-class";
import cookie from "discourse/lib/cookie";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Only links that ask for it get the Speckle-first page; forum regulars arriving
// at /login or /signup see the stock page (ENG-12112).
const LINK_PARAM = "with";
const LINK_VALUE = "speckle";
const PROVIDER = "speckle";

export default class SpeckleFirst extends Component {
  @service login;

  @tracked dismissed = false;

  constructor() {
    super(...arguments);
    if (this.active) {
      this.#rememberOrigin();
    }
  }

  get speckleMethod() {
    return this.login.externalLoginMethods.find((m) => m.name === PROVIDER);
  }

  get active() {
    return (
      !this.dismissed &&
      !!this.speckleMethod &&
      new URLSearchParams(window.location.search).get(LINK_PARAM) ===
        LINK_VALUE &&
      // /signup also hosts the form that finishes an external sign-up; never
      // cover it, or Continue would loop (ENG-12112).
      !document.getElementById("data-authentication")
    );
  }

  get isSignup() {
    return this.args.context === "signup";
  }

  @action
  continueWithSpeckle() {
    this.login.externalLogin(this.speckleMethod, { signup: this.isSignup });
  }

  @action
  showOtherWays() {
    this.dismissed = true;
    const url = new URL(window.location.href);
    url.searchParams.delete(LINK_PARAM);
    window.history.replaceState(window.history.state, "", url);
    schedule("afterRender", () =>
      document.querySelector(".login-body input, .signup-body input")?.focus()
    );
  }

  // Every sign-in method reads the destination_url cookie afterwards, so a docs
  // link's origin survives "Other ways" too. Passkey and email-code login
  // follow that cookie without a server check, so only this forum's own paths
  // are stored, never an off-site URL such as /\evil.example (ENG-12112).
  #rememberOrigin() {
    const origin = new URLSearchParams(window.location.search).get("origin");
    if (!origin) {
      return;
    }
    let url;
    try {
      url = new URL(origin, window.location.origin);
    } catch {
      return;
    }
    if (url.origin === window.location.origin) {
      cookie("destination_url", url.pathname + url.search + url.hash);
    }
  }

  <template>
    {{#if this.active}}
      {{bodyClass "speckle-first-page"}}
      <div class="speckle-first">
        <h1 class="speckle-first__title">
          {{if
            this.isSignup
            (i18n "speckle_first.signup_title")
            (i18n "speckle_first.login_title")
          }}
        </h1>
        <p class="speckle-first__lede">{{i18n "speckle_first.lede"}}</p>
        <DButton
          class="btn-social speckle speckle-first__continue"
          @action={{this.continueWithSpeckle}}
          @icon="speckle-logo"
          @translatedLabel={{i18n "speckle_first.continue"}}
        />
        <DButton
          class="btn-flat btn-text speckle-first__other"
          @action={{this.showOtherWays}}
          @translatedLabel={{if
            this.isSignup
            (i18n "speckle_first.other_ways_signup")
            (i18n "speckle_first.other_ways_login")
          }}
        />
      </div>
    {{/if}}
  </template>
}
