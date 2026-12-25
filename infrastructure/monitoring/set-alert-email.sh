#!/usr/bin/env bash
# Saves the Gmail account that sends alert emails, encrypted, in alert-email.yaml.
# Run it on your Mac, from this repository. It asks for the address and an app password:
#
#   ./infrastructure/monitoring/set-alert-email.sh
#
# It sends you a test email first and saves nothing if Gmail refuses. The password is never
# shown or written to disk in readable form.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
file=infrastructure/monitoring/alert-email.yaml

for tool in curl sops; do
  command -v $tool >/dev/null || { echo "Please install $tool first." >&2; exit 1; }
done

read -rp "Gmail address for the alerts: " email
if ! [[ $email =~ ^[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+$ ]]; then
  echo "Not an email address: $email" >&2
  exit 1
fi

read -rsp "App password (nothing appears while you paste): " password
echo
password=${password//[[:space:]]/} # Google shows it with spaces.
if ! [[ $password =~ ^[A-Za-z]{16}$ ]]; then
  echo "An app password has 16 letters. This is not your normal Google password." >&2
  echo "Make one at https://myaccount.google.com/apppasswords" >&2
  exit 1
fi

echo "Sending a test email..."
# The password goes to curl through a pipe, so it doesn't show up in the list of programs.
if ! curl -sS --max-time 30 --url smtps://smtp.gmail.com:465 \
  --mail-from "$email" --mail-rcpt "$email" --config <(printf 'user = "%s:%s"\n' "$email" "$password") \
  --upload-file - <<MAIL
From: Homelab <$email>
To: <$email>
Subject: Homelab test email

Gmail accepted the app password. Alerts from the cluster will come to this address.
MAIL
then
  echo "Gmail refused, so nothing was saved. Check the address and the app password." >&2
  exit 1
fi

encrypted=$(sops encrypt --filename-override "$file" --input-type yaml --output-type yaml /dev/stdin <<SECRET
apiVersion: v1
kind: Secret
metadata:
  name: alert-email
  namespace: monitoring
  labels:
    # Flux applies a new password right away instead of at its next hourly check.
    reconcile.fluxcd.io/watch: Enabled
type: Opaque
stringData:
  # release.yaml adds these settings to its own.
  values.yaml: |
    alertmanager:
      config:
        global:
          smtp_from: Homelab <$email>
          smtp_auth_username: $email
          smtp_auth_password: $password
        receivers:
          - name: "null"
          - name: email
            email_configs:
              - to: $email
                send_resolved: true
SECRET
)
printf '%s\n' "$encrypted" >"$file"
echo "Done. Check your inbox for the test email. The encrypted settings are in $file"
