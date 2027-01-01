# Notarizing with Apple, for make-dmg.sh. Sourced, not run; needs tools/progress.sh first.
#
#   notary_ready        true if this Mac or CI run has a way to sign in to Apple's notary service
#   notarize FILE       sends FILE (.zip or .dmg) to Apple and waits for the answer; fails if Apple says no
#
# Credentials, first match wins. None of them are ever in the repo.
#   1. App Store Connect API key (what GitHub uses):
#        APPLE_API_KEY_PATH (the .p8 file), APPLE_API_KEY_ID, APPLE_API_ISSUER_ID
#   2. A profile saved in this Mac's keychain (what release.sh uses), made once with
#        xcrun notarytool store-credentials code-cat-notary ...      (see SIGNING.md)
#      Name it something else with NOTARY_PROFILE.
#   3. Apple ID with an app-specific password: APPLE_ID, APPLE_TEAM_ID, APPLE_APP_PASSWORD

NOTARY_PROFILE=${NOTARY_PROFILE:-code-cat-notary}
NOTARY_AUTH=()

notary_ready() {
  if [[ -n $APPLE_API_KEY_PATH && -n $APPLE_API_KEY_ID && -n $APPLE_API_ISSUER_ID ]]; then
    [[ -f $APPLE_API_KEY_PATH ]] || { say "APPLE_API_KEY_PATH doesn't point at a file."; return 1 }
    NOTARY_AUTH=(--key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
  elif [[ -n $APPLE_ID && -n $APPLE_TEAM_ID && -n $APPLE_APP_PASSWORD ]]; then
    NOTARY_AUTH=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD")
  elif xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    NOTARY_AUTH=(--keychain-profile "$NOTARY_PROFILE")
  else
    return 1
  fi
  return 0
}

notarize() {
  local file=$1 out err id state rc=0
  err=$(mktemp)
  # The answer comes as a plist on stdout; progress goes to stderr, kept apart so it can't spoil the plist.
  _cc_capture xcrun notarytool submit "$file" "${NOTARY_AUTH[@]}" --wait --timeout 30m --output-format plist 2>"$err" || rc=$?
  id=$(print -r -- "$out" | plutil -extract id raw - 2>/dev/null || true)
  state=$(print -r -- "$out" | plutil -extract status raw - 2>/dev/null || true)
  if (( rc )) || [[ $state != Accepted ]]; then
    _cc_clear
    print -u2 -r -- "✗ Apple didn't accept $(basename "$file") for notarization (${state:-no answer})."
    cat "$err" >&2; print -u2 -r -- "$out"
    # Apple's log names each file it didn't like and why.
    [[ -n $id ]] && xcrun notarytool log "$id" "${NOTARY_AUTH[@]}" >&2
    rm -f "$err"
    return 1
  fi
  rm -f "$err"
  say "Apple accepted $(basename "$file") (submission $id)."
  return 0
}
