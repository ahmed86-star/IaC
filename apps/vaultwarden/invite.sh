#!/usr/bin/env bash
# Lets one email address create an account in Vaultwarden. Sign-ups stay closed for everyone else.
#
#   ./apps/vaultwarden/invite.sh you@example.com
#
# Vaultwarden can only invite people from its /admin page, which is switched off. So this runs a
# second Vaultwarden next to the real one for a few seconds, with /admin on and a random password.
# It listens only inside the pod, so nobody can reach it from the network.
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "Usage: $0 <email address>" >&2
  exit 1
fi

kubectl -n vaultwarden exec -i deploy/vaultwarden -- sh -s -- "$1" <<'EOF'
set -eu
email=$1
case $email in
  *[!A-Za-z0-9@._+-]* | *@*@* | @* | *@) echo "Not an email address: $email" >&2; exit 1 ;;
  *@*) ;;
  *) echo "Not an email address: $email" >&2; exit 1 ;;
esac

url=http://127.0.0.1:8099
tmp=$(mktemp -d)
token=$(od -An -tx1 -N32 /dev/urandom | tr -d ' \n')

ADMIN_TOKEN=$token ROCKET_ADDRESS=127.0.0.1 ROCKET_PORT=8099 /vaultwarden >"$tmp/log" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null || true; wait $server 2>/dev/null || true; rm -rf "$tmp"' EXIT

tries=0
until curl -fs -o /dev/null "$url/alive"; do
  tries=$((tries + 1))
  if [ $tries -ge 60 ] || ! kill -0 $server 2>/dev/null; then
    echo "The temporary Vaultwarden did not start:" >&2
    tail -n 5 "$tmp/log" >&2
    exit 1
  fi
  sleep 0.5
done

curl -fsS -o /dev/null -c "$tmp/cookies" --data-urlencode "token=$token" "$url/admin"
code=$(curl -s -o "$tmp/answer" -w '%{http_code}' -b "$tmp/cookies" \
  -H 'Content-Type: application/json' -d "{\"email\":\"$email\"}" "$url/admin/invite")

case $code in
  200) echo "Done. $email can now create an account at $DOMAIN/#/signup" ;;
  409) echo "$email already has an account or an invitation." ;;
  *) echo "Vaultwarden refused the invitation (code $code)." >&2; exit 1 ;;
esac
EOF
