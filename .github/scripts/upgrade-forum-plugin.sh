#!/usr/bin/env bash
# Admin → Update → Upgrade for this plugin, via docker_manager.
#
# The forum stores upgrade progress in redis as status:<plugin path>:<commit
# the upgrade started from>. A previous upgrade of that same commit can still
# read "complete". This job only accepts complete or failed after this run has
# reported "running", which the upgrader writes before it fetches.
#
# An upgrade already in progress is waited out, then this job starts its own.
# The one in progress may have fetched origin/main before this push existed.
# There is no DELETE of the progress key: that call also clears the in-progress
# lock, so a second push could cancel the bookkeeping of a run it does not own.
set -euo pipefail

: "${DISCOURSE_URL:=https://speckle.community}"
POLL_SECONDS="${POLL_SECONDS:-15}"
DEADLINE_SECONDS="${DEADLINE_SECONDS:-$((45 * 60))}"
# Rails has to boot before the upgrader writes "running". Longer than that,
# and this job looks again instead of trusting a stale "complete".
START_GRACE_SECONDS="${START_GRACE_SECONDS:-180}"

# docker_manager's upgrade runner raises when the requesting user's id is <= 0,
# before it writes "running". The system user is -1, so acting as it never
# upgrades anything (scripts/docker_manager_upgrade.rb in discourse/docker_manager).
if [[ -z "${DISCOURSE_API_USERNAME:-}" || "$DISCOURSE_API_USERNAME" == "system" ]]; then
  echo "DISCOURSE_API_USERNAME must name a real admin account on the forum, not ${DISCOURSE_API_USERNAME:-an empty value}. Set it as an Actions variable on the forum environment; DISCOURSE_API_KEY must be able to act as that user." >&2
  exit 1
fi

if [[ -z "${DISCOURSE_API_KEY:-}" ]]; then
  echo "DISCOURSE_API_KEY is not set. Add it as a secret on the forum environment: an admin API key that can act as ${DISCOURSE_API_USERNAME}. Do not add it as a repository secret; a pull request from this repo can read those." >&2
  exit 1
fi

case "$DISCOURSE_API_KEY" in
  *[$'\n\r"']*)
    echo "DISCOURSE_API_KEY contains a character this job will not put in a curl config." >&2
    exit 1
    ;;
esac
case "$DISCOURSE_API_USERNAME" in
  *[$'\n\r"']*)
    echo "DISCOURSE_API_USERNAME contains a character this job will not put in a curl config." >&2
    exit 1
    ;;
esac

command -v curl >/dev/null || {
  echo "curl is required" >&2
  exit 1
}
command -v jq >/dev/null || {
  echo "jq is required" >&2
  exit 1
}

DISCOURSE_URL="${DISCOURSE_URL%/}"

CURL_CFG=$(mktemp)
trap 'rm -f "$CURL_CFG"' EXIT
chmod 600 "$CURL_CFG"
cat >"$CURL_CFG" <<EOF
header = "Api-Key: ${DISCOURSE_API_KEY}"
header = "Api-Username: ${DISCOURSE_API_USERNAME}"
header = "Accept: application/json"
user-agent = "speckle-community-plugin-ci"
EOF

plugin_name=$(sed -n 's/^# name: *//p' plugin.rb | head -n1)
if [[ -z "$plugin_name" ]]; then
  echo "plugin.rb has no # name: line" >&2
  exit 1
fi

deadline=$((SECONDS + DEADLINE_SECONDS))

# Connection failures are HTTP 000 so the poll can ride out the reload.
request() {
  local method="$1" url="$2"
  shift 2
  local out rc
  out=$(mktemp)
  set +e
  RESP_CODE=$(curl -sS --config "$CURL_CFG" -X "$method" -o "$out" -w '%{http_code}' "$@" "$url")
  rc=$?
  set -e
  if [[ $rc -ne 0 || -z "${RESP_CODE:-}" ]]; then
    RESP_CODE=000
  fi
  RESP_BODY=$(cat "$out" || true)
  rm -f "$out"
}

retryable() {
  case "$1" in
    000 | 408 | 429 | 500 | 502 | 503 | 504) return 0 ;;
    *) return 1 ;;
  esac
}

show_body() {
  printf '%s\n' "$1" | head -c 2000 >&2 || true
  echo >&2
}

# 0 on HTTP 200, 1 when the poll should retry, exit on an answer that will not change.
accept_http() {
  local what="$1"
  if [[ "$RESP_CODE" == "200" ]]; then
    return 0
  fi
  if retryable "$RESP_CODE"; then
    echo "$what returned HTTP ${RESP_CODE}; retrying" >&2
    return 1
  fi
  echo "$what failed with HTTP ${RESP_CODE}" >&2
  show_body "$RESP_BODY"
  exit 1
}

sleep_or_stop() {
  if ((SECONDS >= deadline)); then
    echo "Timed out after ${DEADLINE_SECONDS}s waiting for the forum upgrade." >&2
    exit 1
  fi
  sleep "$POLL_SECONDS"
}

# Sets PATH_ON_DISK, VERSION, UPGRADING. Returns 1 when the GET should be retried.
load_repo() {
  request GET "$DISCOURSE_URL/admin/docker/repos"
  accept_http "GET /admin/docker/repos" || return 1
  local parsed kind
  if ! parsed=$(printf '%s' "$RESP_BODY" | jq -r --arg name "$plugin_name" '
    [.repos[]? | select(.name == $name)] as $hits
    | if ($hits | length) == 0 then
        "missing\t" + ([.repos[]?.name // empty] | join(", "))
      elif ($hits | length) > 1 then
        "many\t" + ($hits | length | tostring)
      else
        $hits[0]
        | [.path // "", .version // "", (if .upgrading == true then "yes" else "no" end)]
        | join("\t")
      end
  '); then
    echo "GET /admin/docker/repos did not return the repo list; retrying" >&2
    return 1
  fi
  kind=${parsed%%$'\t'*}
  if [[ "$kind" == "missing" ]]; then
    echo "Forum has no plugin named ${plugin_name}. Names: ${parsed#*$'\t'}" >&2
    exit 1
  fi
  if [[ "$kind" == "many" ]]; then
    echo "Forum returned more than one repo named ${plugin_name}" >&2
    exit 1
  fi
  IFS=$'\t' read -r PATH_ON_DISK VERSION UPGRADING <<<"$parsed"
  if [[ "$PATH_ON_DISK" != /* || -z "$VERSION" ]]; then
    echo "Forum repo ${plugin_name} has path '${PATH_ON_DISK}' and version '${VERSION}'" >&2
    exit 1
  fi
}

# Sets PROGRESS_STATUS, PROGRESS_PCT, PROGRESS_LOGS. Returns 1 when the poll should retry.
read_progress() {
  local row
  request GET "$DISCOURSE_URL/admin/docker/progress" \
    --get \
    --data-urlencode "path=${PATH_ON_DISK}" \
    --data-urlencode "version=${VERSION}"
  accept_http "GET /admin/docker/progress" || return 1
  if ! row=$(printf '%s' "$RESP_BODY" | jq -r '[.progress.status // "", (.progress.percentage // 0 | tostring)] | join("\t")'); then
    echo "GET /admin/docker/progress did not return progress; retrying" >&2
    return 1
  fi
  PROGRESS_STATUS=${row%%$'\t'*}
  PROGRESS_PCT=${row#*$'\t'}
  PROGRESS_LOGS=$(printf '%s' "$RESP_BODY" | jq -r '.progress.logs // empty' || true)
}

dump_logs() {
  printf '%s\n' "$PROGRESS_LOGS" | tail -n 200 >&2 || true
}

# Waits for a run this job does not own. Sets LAST_TERMINAL.
wait_until_terminal() {
  while ((SECONDS < deadline)); do
    if read_progress; then
      echo "in-progress upgrade: ${PROGRESS_STATUS:-none} ${PROGRESS_PCT}%"
      case "$PROGRESS_STATUS" in
        complete | failed)
          LAST_TERMINAL=$PROGRESS_STATUS
          return 0
          ;;
      esac
    fi
    sleep_or_stop
  done
  echo "Timed out waiting for the forum upgrade already in progress." >&2
  exit 1
}

post_upgrade() {
  local trimmed
  request POST "$DISCOURSE_URL/admin/docker/update" \
    --data-urlencode "path=${PATH_ON_DISK}" \
    --data-urlencode "version=${VERSION}"
  accept_http "POST /admin/docker/update" || return 1
  trimmed=$(printf '%s' "$RESP_BODY" | tr -d '[:space:]')
  if [[ "$trimmed" != "OK" ]]; then
    echo "POST /admin/docker/update did not return OK" >&2
    show_body "$RESP_BODY"
    exit 1
  fi
}

# Returns 0 on a complete that followed "running", exits 1 on failure,
# returns 2 if this run never wrote "running" inside the grace period.
poll_ours() {
  local grace_end=$((SECONDS + START_GRACE_SECONDS))
  local seen_running=false
  while ((SECONDS < deadline)); do
    if read_progress; then
      echo "upgrade: ${PROGRESS_STATUS:-none} ${PROGRESS_PCT}%"
      if [[ "$PROGRESS_STATUS" == "running" ]]; then
        seen_running=true
      fi
      if [[ "$seen_running" == true && "$PROGRESS_STATUS" == "complete" ]]; then
        return 0
      fi
      if [[ "$seen_running" == true && "$PROGRESS_STATUS" == "failed" ]]; then
        echo "Forum upgrade failed." >&2
        dump_logs
        exit 1
      fi
    fi
    if [[ "$seen_running" == false ]] && ((SECONDS >= grace_end)); then
      echo "Upgrade did not mark itself running within ${START_GRACE_SECONDS}s." >&2
      return 2
    fi
    sleep_or_stop
  done
  echo "Timed out waiting for the forum upgrade." >&2
  exit 1
}

check_api_user() {
  local id="" admin=""
  while ((SECONDS < deadline)); do
    request GET "$DISCOURSE_URL/session/current.json"
    if accept_http "GET /session/current.json"; then
      local row
      if row=$(printf '%s' "$RESP_BODY" | jq -r '.current_user | [(.id // 0 | tostring), (if .admin == true then "yes" else "no" end)] | join("\t")'); then
        IFS=$'\t' read -r id admin <<<"$row"
        break
      fi
      echo "GET /session/current.json did not return JSON; retrying" >&2
    fi
    sleep_or_stop
  done
  if [[ -z "$id" ]]; then
    echo "Timed out after ${DEADLINE_SECONDS}s checking which user the API key acts as." >&2
    exit 1
  fi
  if [[ ! "$id" =~ ^-?[0-9]+$ ]] || ((id <= 0)) || [[ "$admin" != "yes" ]]; then
    echo "The API key acts as ${DISCOURSE_API_USERNAME} (user id ${id}, admin: ${admin}). The forum upgrade needs an admin with a positive user id." >&2
    exit 1
  fi
}

check_api_user
echo "Upgrading ${plugin_name} on ${DISCOURSE_URL}"

posted=""
while ((SECONDS < deadline)); do
  if ! load_repo; then
    sleep_or_stop
    continue
  fi
  if [[ "$UPGRADING" == "yes" ]]; then
    # The version on an in-progress repo is the commit that run started from.
    # When it is the commit this job just posted, that run is ours.
    if [[ -n "$posted" && "$VERSION" == "$posted" ]]; then
      echo "Waiting for the upgrade this job started."
      wait_until_terminal
      if [[ "$LAST_TERMINAL" == "complete" ]]; then
        echo "Forum upgrade complete."
        exit 0
      fi
      echo "Forum upgrade failed." >&2
      dump_logs
      exit 1
    fi
    echo "An upgrade is already running for ${PATH_ON_DISK} at ${VERSION}; waiting."
    wait_until_terminal
    sleep_or_stop
    continue
  fi
  echo "Starting upgrade of ${PATH_ON_DISK} from ${VERSION}"
  if ! post_upgrade; then
    sleep_or_stop
    continue
  fi
  posted=$VERSION
  if poll_ours; then
    echo "Forum upgrade complete."
    exit 0
  fi
done

echo "Timed out waiting for the forum upgrade." >&2
exit 1
