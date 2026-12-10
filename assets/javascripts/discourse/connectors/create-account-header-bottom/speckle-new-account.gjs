import Component from "@glimmer/component";
import { getOwner } from "@ember/owner";
import cookie from "discourse/lib/cookie";
import { i18n } from "discourse-i18n";

// Core already offers "Log In to link" below; this says why the form appeared
// after Continue with Speckle, which otherwise reads as a sign-up nobody asked
// for (ENG-12112).
export default class SpeckleNewAccount extends Component {
  // Core routes the "Log In to link" click in-app, and its login route records
  // the page URL (/signup, which it refuses) instead of /associate/:token, so
  // the member logs in and the Speckle link is dropped. Set the destination
  // only on that click, so a stale token never outlives an abandoned form.
  #keepAssociateDestination = (event) => {
    const url = this.signup?.authOptions?.associate_url;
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

  get fromSpeckle() {
    return this.signup?.authOptions?.auth_provider === "speckle";
  }

  <template>
    {{#if this.fromSpeckle}}
      <p class="speckle-new-account">{{i18n
          "speckle_first.new_account"
          email=this.signup.accountEmail
        }}</p>
    {{/if}}
  </template>
}
