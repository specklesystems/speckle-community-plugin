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
const PARAM = "with";
const VALUE = "speckle";

export default class SpeckleFirst extends Component {
  @service login;

  @tracked dismissed = false;

  constructor() {
    super(...arguments);
    if (this.active) {
      this.#rememberOrigin();
    }
  }

  get speckle() {
    return this.login.externalLoginMethods.find((m) => m.name === VALUE);
  }

  get active() {
    return (
      !this.dismissed &&
      !!this.speckle &&
      new URLSearchParams(window.location.search).get(PARAM) === VALUE &&
      // /signup also hosts the form that finishes an external sign-up; never
      // cover it, or Continue would loop.
      !document.getElementById("data-authentication")
    );
  }

  get isSignup() {
    return this.args.context === "signup";
  }

  @action
  continueWithSpeckle() {
    this.login.externalLogin(this.speckle, { signup: this.isSignup });
  }

  @action
  showOtherWays() {
    this.dismissed = true;
    const url = new URL(window.location.href);
    url.searchParams.delete(PARAM);
    window.history.replaceState(window.history.state, "", url);
    schedule("afterRender", () =>
      document.querySelector(".login-body input, .signup-body input")?.focus()
    );
  }

  // Discourse sends every sign-in method, not just Speckle, to the
  // destination_url cookie afterwards, so a docs link's origin survives
  // "Other ways" too. Same-site paths only; the server re-checks.
  #rememberOrigin() {
    const origin = new URLSearchParams(window.location.search).get("origin");
    if (origin?.startsWith("/") && !origin.startsWith("//")) {
      cookie("destination_url", origin);
    }
  }

  <template>
    {{#if this.active}}
      {{bodyClass "speckle-first"}}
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
