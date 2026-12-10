#!/bin/bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive SYSTEMD_OFFLINE=1
work=/run/kitchen/work
policy=/usr/sbin/policy-rc.d
backup=/usr/sbin/.kitchen-raw-image-policy-rc.d
temporary_policy='#!/bin/sh
# kitchen-raw-image parity build
exit 101'
restore_policy() {
  if [[ -f "$policy" && $(cat "$policy") == "$temporary_policy" ]]; then
    rm "$policy"
  fi
  if [[ -e "$backup" || -L "$backup" ]]; then
    mv -T "$backup" "$policy"
  fi
}
# A killed helper may leave the marker on the private work image. Restore
# the original before attempting convergence again.
restore_policy
if [[ -e "$policy" || -L "$policy" ]]; then
  mv -T "$policy" "$backup"
fi
trap restore_policy EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
printf '%s\n' "$temporary_policy" >"$work/policy-rc.d"
install -m 0755 "$work/policy-rc.d" "$policy"

mkdir -p "$work/cache"
cat >"$work/client.rb" <<'RUBY'
cookbook_path ['/run/kitchen/work/data/cookbooks']
file_cache_path '/run/kitchen/work/cache'
file_backup_path '/run/kitchen/work/cache/backup'
checksum_path '/run/kitchen/work/cache/checksums'
lockfile '/run/kitchen/work/cache/client.lock'
client_key '/run/kitchen/work/cache/client.pem'
validation_key '/run/kitchen/work/cache/validation.pem'
local_mode true
chef_license 'accept-no-persist'
RUBY
/opt/cinc/bin/cinc-client -z -c "$work/client.rb" -j "$work/data/inputs.json"
