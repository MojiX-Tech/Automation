#!/bin/bash
# Runs inside the test machine after the role unattended_upgrades.
set -euo pipefail
step() { echo; echo "== $1"; }

# the boot-time package jobs must not hold the package lock
wait_for_apt() {
    for _ in $(seq 1 120); do
        systemctl is-active -q apt-daily.service apt-daily-upgrade.service || return 0
        sleep 5
    done
    echo "The package jobs of the machine did not finish"; exit 1
}

step "Versions"
# shellcheck disable=SC1091
. /etc/os-release; echo "${PRETTY_NAME} (${VERSION_CODENAME})"
dpkg-query -W unattended-upgrades

step "The file of the role, and the files of the distribution untouched"
test -s /etc/apt/apt.conf.d/90unattended-upgrades-local
test -s /etc/apt/apt.conf.d/50unattended-upgrades
dpkg --verify unattended-upgrades

step "The settings as apt reads them"
apt-config dump > /tmp/apt-config.txt
grep -F 'APT::Periodic::Update-Package-Lists "1";' /tmp/apt-config.txt
grep -F 'APT::Periodic::Unattended-Upgrade "1";' /tmp/apt-config.txt
grep -F 'Unattended-Upgrade::Automatic-Reboot "false";' /tmp/apt-config.txt
grep -F 'Unattended-Upgrade::Remove-Unused-Dependencies "false";' /tmp/apt-config.txt
if grep -F 'Unattended-Upgrade::Mail ' /tmp/apt-config.txt; then
    echo "A mail receiver is set although none was asked for"; exit 1
fi

step "The timers of apt run, at the time of the distribution"
systemctl is-enabled apt-daily.timer apt-daily-upgrade.timer
systemctl is-active apt-daily.timer apt-daily-upgrade.timer
test ! -e /etc/systemd/system/apt-daily-upgrade.timer.d/schedule.conf
systemctl list-timers 'apt-daily*' --no-pager

step "A trial run works and allows the security updates of the distribution"
wait_for_apt
unattended-upgrade --dry-run --debug > /tmp/dry.txt 2>&1 || { tail -n 40 /tmp/dry.txt; exit 1; }
grep -E '^Allowed origins are:' /tmp/dry.txt | tee /tmp/origins.txt
grep -qi 'security' /tmp/origins.txt
grep -E '^(Packages that will be upgraded:|No packages found)' /tmp/dry.txt || true

echo
echo "ALL CHECKS PASSED"
