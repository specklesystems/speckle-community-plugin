import Component from "@glimmer/component";
import { getOwner } from "@ember/owner";
import cookie from "discourse/lib/cookie";
import { i18n } from "discourse-i18n";

// Says why the account form appeared after a Speckle sign-in, which otherwise
// reads as a sign-up nobody asked for, and points members at "Log In to link"
// (ENG-12112).
export default class SpeckleNewAccount extends Component {
  // Without this, "Log In to link" logs the member in and drops the
  // /associate token, so Speckle never gets connected. Set the destination only
  // on that click, so a stale token never outlives an abandoned form
  // (ENG-12112).
  #keepAssociateDestination = (event) => {
    const url = this.authOptions?.associate_url;
    if (
      this.fromSpeckle &&
      url &&
      event.target.closest?.(".create-account-associate-link a")
    ) {
      cookie("destination_url", url);
    }
  };

  constructor() {
    super(...arguments);
    document.addEventListener("click", this.#keepAssociateDestination, true);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    document.removeEventListener("click", this.#keepAssociateDestination, true);
  }

  get signup() {
    return getOwner(this).lookup("controller:signup");
  }

  get authOptions() {
    return this.signup?.authOptions;
  }

  get fromSpeckle() {
    return this.authOptions?.auth_provider === "speckle";
  }

  // An unverified Speckle email is never matched to a forum account
  // (ADR-0001), so "no forum account uses it" could be false (ENG-12112).
  get explains() {
    return this.fromSpeckle && this.authOptions.email_valid;
  }

  <template>
    {{#if this.explains}}
      <p class="speckle-new-account">{{i18n
          "speckle_first.new_account"
          email=this.signup.accountEmail
        }}</p>
    {{/if}}
  </template>
}
