#!/usr/bin/env bash
# t3-opencode entrypoint: install the opencode config + relay pin plugin,
# patch t3 text generation, wire git for GitLab, then start the t3 server.
set -euo pipefail

: "${T3CODE_AUTH_TOKEN:?T3CODE_AUTH_TOKEN is required}"
: "${RELAY_BASE_URL:?RELAY_BASE_URL is required}"
: "${LITELLM_API_KEY:?LITELLM_API_KEY is required}"
: "${PRIMARY_MODEL_ID:?PRIMARY_MODEL_ID is required}"
: "${SMALL_MODEL_ID:?SMALL_MODEL_ID is required}"
: "${GITLAB_HOST:?GITLAB_HOST is required}"

export T3CODE_HOME="${T3CODE_HOME:-$HOME/.t3}"
export T3CODE_HOST="${T3CODE_HOST:-0.0.0.0}"
export T3CODE_PORT="${T3CODE_PORT:-3773}"
export T3CODE_NO_BROWSER=true

# --- opencode config + relay pin plugin ---
# Config dir is mounted :ro from ~/.config/t3-opencode; the boot copies live in
# the state volume because the plugin dir has to be writable by opencode.
mkdir -p "$HOME/.config/opencode/plugins" "$HOME/.local/share/opencode"
cp /etc/t3code/opencode.jsonc "$HOME/.config/opencode/opencode.jsonc"
cp /etc/t3code/pin-inference.js "$HOME/.config/opencode/plugins/pin-inference.js"

# --- t3 text generation: force opencode (not codex) ---
# t3's text generation (thread titles, commit messages, branch names, PR
# content) defaults to the codex provider. When codex isn't installed the
# fallback re-selects codex anyway (known bug: pingdotgg/t3code#7533), so
# every text generation call fails. Set the selection to opencode explicitly
# with the small model from opencode.jsonc. Re-applied on every container
# start so it survives t3 rewriting settings.json on exit.
SETTINGS_DIR="$T3CODE_HOME/userdata"
SETTINGS_FILE="$SETTINGS_DIR/settings.json"
mkdir -p "$SETTINGS_DIR"
sed -e "s|__SMALL_MODEL__|relay/${SMALL_MODEL_ID}|g" \
    /etc/t3code/t3code-settings.json > "$SETTINGS_DIR/patch.json"
node -e '
  const fs = require("fs");
  const p = process.argv[1];
  const patch = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
  let s = {};
  try { s = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
  Object.assign(s, patch);
  fs.writeFileSync(p, JSON.stringify(s, null, 2));
' "$SETTINGS_FILE" "$SETTINGS_DIR/patch.json"

# --- git ---
# gitconfig comes from ~/.config/t3-opencode/gitconfig (:ro), copied here so
# git config --global has somewhere to write.
cp /etc/t3code/gitconfig "$HOME/.gitconfig"

# t3code's clone UI uses SSH-form URLs, which need a key; rewrite to HTTPS
# so the glab credential helper applies. Unset-all + add (not replace-all,
# which would wipe the first value since both share the same key) keeps
# restarts idempotent without losing either rewrite.
git config --global --unset-all url."https://${GITLAB_HOST}/".insteadOf 2>/dev/null || true
git config --global --add url."https://${GITLAB_HOST}/".insteadOf "git@${GITLAB_HOST}:"
git config --global --add url."https://${GITLAB_HOST}/".insteadOf "ssh://git@${GITLAB_HOST}/"

# Rebase on pull so a diverged branch reconciles instead of refusing a bare pull.
git config --global pull.rebase true

T3_ARGS=(
  --host "$T3CODE_HOST"
  --port "$T3CODE_PORT"
  --base-dir "$T3CODE_HOME"
  --no-browser
)

# Exec the runtime, not the npm launcher: the launcher SIGKILLs it 5s after SIGTERM.
T3_VERSION="$(node -p "require('$(npm root -g 2>/dev/null)/t3/package.json').version" 2>/dev/null || true)"
T3_RUNTIME="$T3CODE_HOME/runtime/versions/$T3_VERSION/t3"
echo "Starting t3 server on ${T3CODE_HOST}:${T3CODE_PORT}..."
if [ -n "$T3_VERSION" ] && [ -x "$T3_RUNTIME" ]; then
  echo "t3: runtime $T3_VERSION"
  exec "$T3_RUNTIME" "${T3_ARGS[@]}"
fi
echo "t3: launcher"
exec t3 "${T3_ARGS[@]}"
