#!/bin/bash
# Runs inside the test machine after the role psad.
set -euo pipefail
step() { echo; echo "== $1"; }

step "Versions"
# shellcheck disable=SC1091
. /etc/os-release; echo "${PRETTY_NAME} (${VERSION_CODENAME})"
psad --Version 2>&1 | head -n 3

step "Files of the role"
test -s /etc/psad/psad-log.nft
test -s /etc/systemd/system/psad-log.service
grep -E '^(EMAIL_ADDRESSES|EMAIL_ALERT_DANGER_LEVEL|ENABLE_FW_MSG_READ_CMD|FW_MSG_READ_CMD|FW_MSG_READ_CMD_ARGS|ENABLE_FW_LOGGING_CHECK)\s' /etc/psad/psad.conf

step "The log rule is loaded and psad runs"
systemctl is-active psad-log
systemctl is-enabled psad-log
nft list table inet psad_log
systemctl is-active psad
systemctl is-enabled psad

step "The mail server that came with psad does not listen on the network"
dpkg -l | awk '$1 == "ii" && $2 ~ /^(exim4-daemon|postfix|rsyslog|bsd-mailx|iptables|whois)/ {print $2, $3}'
ss -H -lnt 'sport = :25' | tee /tmp/smtp.txt
if awk '{print $4}' /tmp/smtp.txt | grep -vE '^(127\.0\.0\.1|\[::1\]):25$' | grep -q .; then
    echo "Port 25 is open to the network"; exit 1
fi

step "A visit of a service port is not logged"
# a second machine on a network of its own: 192.0.2.2 talks to this one at 192.0.2.1
ip netns add scanner
ip link add psad-test type veth peer name psad-peer
ip link set psad-peer netns scanner
ip addr add 192.0.2.1/24 dev psad-test
ip link set psad-test up
ip netns exec scanner ip addr add 192.0.2.2/24 dev psad-peer
ip netns exec scanner ip link set psad-peer up
ip netns exec scanner ip link set lo up
sleep 1
ip netns exec scanner timeout 3 bash -c '< /dev/tcp/192.0.2.1/22' || true
sleep 2
if journalctl -k --since "-1min" | grep 'psad: ' | grep -q 'SRC=192.0.2.2'; then
    echo "The visit of port 22 was logged"; exit 1
fi

step "A port scan is logged"
rm -f /tmp/mail.out
ip netns exec scanner bash -c 'for port in $(seq 2000 2399); do timeout 0.2 bash -c "< /dev/tcp/192.0.2.1/${port}" 2>/dev/null || true; done'
sleep 2
logged=$(journalctl -k --since "-5min" | grep 'psad: ' | grep -c 'SRC=192.0.2.2' || true)
echo "logged packets from the scanner: ${logged}"
[ "${logged}" -ge 150 ]

step "psad sees the scanner and sends a mail"
for _ in $(seq 1 24); do
    if [ -s /tmp/mail.out ]; then break; fi
    sleep 5
done
psad --Status 2>&1 | grep -B2 -A12 '192.0.2.2' | head -n 30 || true
test -d /var/log/psad/192.0.2.2
head -n 12 /tmp/mail.out
grep -q '192.0.2.2' /tmp/mail.out

echo
echo "ALL CHECKS PASSED"
