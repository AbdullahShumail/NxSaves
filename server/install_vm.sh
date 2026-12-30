#!/usr/bin/env bash
# Turns a fresh Ubuntu machine (24.04 or newer) into an NxSaves server that starts by itself, keeps
# yt-dlp up to date and has its own https:// address. Made for Oracle Cloud's free VMs.
#
#   sudo bash install_vm.sh [--address 129.151.10.20]
#
# Run it again at any time: it updates the server, or finishes an install that stopped half-way.
# From Windows, deploy_vm.ps1 copies the files over and runs this. ORACLE.md is the full guide.
set -euo pipefail

APP=/opt/nxsaves       # the server and its Python packages
DATA=/var/lib/nxsaves  # the access token and downloads in progress
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

address="" host="" light="" anyway=0 self_signed=0
while [ $# -gt 0 ]; do
  case $1 in
    --address) address=${2:?}; shift 2 ;;    # this machine's public IP (looked up if left out)
    --host) host=${2:?}; shift 2 ;;          # your own domain name that points here
    --light) light=1; shift ;;               # treat it as a small machine whatever its memory
    --anyway) anyway=1; shift ;;             # carry on even if YouTube and Instagram both refuse
    --self-signed) self_signed=1; shift ;;   # only for trying this script off the internet
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

step() { printf '\n== %s\n' "$*"; }
stop() { printf '\n%s\n' "$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || stop "Run this with sudo."
. /etc/os-release
if [ "${ID:-}" != ubuntu ] || dpkg --compare-versions "${VERSION_ID:-0}" lt 24.04; then
  stop "This machine has ${PRETTY_NAME:-another system}, but yt-dlp needs the newer Python of Ubuntu 24.04 or later.
Create the machine again and choose the image \"Canonical Ubuntu 24.04\"."
fi
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_SUSPEND=1
apt() { apt-get -y -qq -o DPkg::Lock::Timeout=600 "$@" >/dev/null; }
refresh() { # a new machine is often still busy with its own first update
  local try
  for try in 1 2 3 4 5 6; do apt update && return; sleep 20; done
  stop "Ubuntu's package list couldn't be updated. Wait a few minutes and run this again."
}

memory=$(awk '/^MemTotal/ {print int($2 / 1024)}' /proc/meminfo)
[ -n "$light" ] || { [ "$memory" -lt 2000 ] && light=1 || light=0; }

if [ "$light" = 1 ] && [ -z "$(swapon --show --noheadings)" ]; then
  step "Adding 2 GB of swap, because this machine has little memory"
  if fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile; then
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  else
    rm -f /swapfile
    echo "   That didn't work here, so carrying on without it."
  fi
fi

step "Installing ffmpeg and Python (a small machine needs a few minutes)"
command -v curl >/dev/null || { refresh; apt install curl ca-certificates; }
curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key -o /usr/share/keyrings/caddy-stable.asc
chmod 644 /usr/share/keyrings/caddy-stable.asc
echo "deb [signed-by=/usr/share/keyrings/caddy-stable.asc] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main" \
  > /etc/apt/sources.list.d/caddy-stable.list
refresh
apt install --no-install-recommends python3-venv ffmpeg ca-certificates

step "Installing the server"
id nxsaves >/dev/null 2>&1 || useradd --system --home-dir "$DATA" --shell /usr/sbin/nologin nxsaves
install -d -m 755 "$APP"
install -d -m 700 -o nxsaves -g nxsaves "$DATA"
install -m 644 "$HERE/nxsaves_server.py" "$HERE/requirements.txt" "$APP/"
[ -x "$APP/venv/bin/pip" ] || python3 -m venv "$APP/venv"
# Ready-built packages only: compiling would take forever on a small machine. If one is missing, the
# minimum version makes pip stop instead of quietly falling back to an old yt-dlp. Deno (also a
# Python package) solves YouTube's JavaScript puzzles.
"$APP/venv/bin/pip" install --quiet --disable-pip-version-check --no-cache-dir --only-binary :all: \
  --upgrade -r "$APP/requirements.txt" "yt-dlp[default,curl-cffi,deno]>=2026.11.23"

if [ ! -s "$DATA/token.txt" ]; then
  # It has to be typed on a phone, so 16 clear characters (about 79 bits) instead of a long code.
  "$APP/venv/bin/python" - > "$DATA/token.txt" <<'EOF'
import secrets
print("-".join("".join(secrets.choice("abcdefghjkmnpqrstuvwxyz23456789") for _ in range(4)) for _ in range(4)))
EOF
  chown nxsaves:nxsaves "$DATA/token.txt"
  chmod 600 "$DATA/token.txt"
fi
token=$(cat "$DATA/token.txt")

[ -f /etc/nxsaves.env ] || cat > /etc/nxsaves.env <<EOF
# Settings for the NxSaves server (listed at the top of $APP/nxsaves_server.py).
# After a change: sudo systemctl restart nxsaves
NXSAVES_LIGHT=$light
EOF

cat > "$APP/update.sh" <<'EOF'
#!/bin/sh
# Run every night: gets the newest yt-dlp, because sites change often, and restarts the server only
# if something was updated. The app picks an interrupted download up again by itself.
set -e
cd /opt/nxsaves
before=$(venv/bin/pip freeze)
version=$(venv/bin/python -c "from yt_dlp.version import __version__ as v; print(v)")
venv/bin/pip install --quiet --disable-pip-version-check --no-cache-dir --only-binary :all: \
  --upgrade "yt-dlp[default,curl-cffi,deno]>=$version"
[ "$before" = "$(venv/bin/pip freeze)" ] || systemctl try-restart nxsaves
EOF
chmod 755 "$APP/update.sh"

cat > /etc/systemd/system/nxsaves.service <<EOF
[Unit]
Description=NxSaves server
Wants=network-online.target
After=network-online.target

[Service]
User=nxsaves
WorkingDirectory=$APP
Environment=PATH=$APP/venv/bin:/usr/local/bin:/usr/bin:/bin PYTHONUNBUFFERED=1 NXSAVES_DATA=$DATA
EnvironmentFile=/etc/nxsaves.env
# Only Caddy, on this machine, talks to it directly.
ExecStart=$APP/venv/bin/python nxsaves_server.py --host 127.0.0.1 --port 8765
Restart=always
RestartSec=5
# If memory runs out, lose that one download and not the whole server.
OOMPolicy=continue
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=$DATA

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/nxsaves-update.service <<EOF
[Unit]
Description=Update yt-dlp for the NxSaves server
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=$APP/update.sh
EOF

cat > /etc/systemd/system/nxsaves-update.timer <<'EOF'
[Unit]
Description=Update yt-dlp for the NxSaves server every night

[Timer]
OnCalendar=*-*-* 04:00
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload

step "Checking whether YouTube and Instagram answer this machine"
answers=0
(
  cd "$APP"
  set -a; . /etc/nxsaves.env; set +a
  runuser -u nxsaves -- env HOME="$DATA" PATH="$APP/venv/bin:$PATH" NXSAVES_DATA="$DATA" \
    "$APP/venv/bin/python" nxsaves_server.py --check
) || answers=$?
case $answers in
  0) ;;
  3) echo "   One of them refuses this machine's address. The other works, so carrying on." ;;
  4) [ "$anyway" = 1 ] || stop "Both refuse this machine's address, so setup stopped here and nothing was opened to the internet.
See \"If both sites refuse\" in ORACLE.md." ;;
  *) stop "The check itself failed (code $answers). The lines above say why." ;;
esac

step "Setting up the https:// address"
apt install caddy
[ -n "$address$host" ] || address=$(curl -4fsS --max-time 20 https://checkip.amazonaws.com || true)
if [ -z "$host" ]; then
  [[ $address =~ ^[0-9]+(\.[0-9]+){3}$ ]] || stop "This machine's public IP couldn't be found. Add it: --address 129.151.10.20"
  # Both services turn 129-151-10-20.sslip.io into 129.151.10.20, so no domain has to be bought.
  host="${address//./-}.sslip.io ${address//./-}.nip.io"
fi
tls="" trust=""
[ "$self_signed" = 0 ] || { tls="tls internal"; trust="--insecure"; }
grep -q "NxSaves" /etc/caddy/Caddyfile || cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.before-nxsaves
cat > /etc/caddy/Caddyfile <<EOF
# NxSaves: gets and renews the certificate, then passes requests on to the server.
{
	servers {
		protocols h1 h2
	}
}

${host// /, } {
	$tls
	request_body {
		max_size 64KB
	}
	reverse_proxy 127.0.0.1:8765
}
EOF
# Let Ubuntu's own automatic updates cover Caddy as well.
echo 'Unattended-Upgrade::Origins-Pattern:: "site=dl.cloudsmith.io";' > /etc/apt/apt.conf.d/52nxsaves-caddy

# Oracle's Ubuntu images block everything except SSH inside the machine too.
if command -v iptables >/dev/null && iptables -S INPUT | grep -qE -- '-j (REJECT|DROP)'; then
  for port in 80 443; do
    iptables -C INPUT -p tcp --dport $port -j ACCEPT 2>/dev/null || iptables -I INPUT -p tcp --dport $port -j ACCEPT
  done
  ! command -v netfilter-persistent >/dev/null || netfilter-persistent save >/dev/null 2>&1
fi
if command -v ufw >/dev/null && ufw status | grep -q '^Status: active'; then ufw allow 80,443/tcp >/dev/null; fi

systemctl enable --quiet nxsaves.service nxsaves-update.timer caddy.service
systemctl restart nxsaves.service nxsaves-update.timer caddy.service

for _ in $(seq 1 90); do curl -s --max-time 5 -o /dev/null http://127.0.0.1:8765/ && break; sleep 2; done
curl -s --max-time 5 -o /dev/null http://127.0.0.1:8765/ ||
  stop "The server didn't start. See why with: sudo journalctl -u nxsaves -n 50"

# This only works once a certificate has arrived, and that needs both ports open to the internet.
name=""
for _ in $(seq 1 30); do
  for try in $host; do
    if curl -fsS $trust --max-time 10 --resolve "$try:443:127.0.0.1" -H "Authorization: Bearer $token" \
      -o /dev/null "https://$try/api/health" 2>/dev/null; then name=$try; break 2; fi
  done
  sleep 4
done
[ -n "$name" ] || stop "The server runs, but the internet can't reach it on ports 80 and 443 yet, so it has no certificate.
Do \"Open the ports\" in ORACLE.md, wait a minute and run the same command again."
echo "https://$name" > "$DATA/address.txt"

step "Done. On the iPhone, open NxSaves > Settings and enter:"
printf '\n   Address   https://%s\n   Token     %s\n\nThen tap Connect.\n' "$name" "$token"
