#!/usr/bin/env bash
# Creates privatevm in UTM on the Mac:
#
#   1. asks for arne's password and hashes it here (the hash goes into the VM,
#      the password nowhere)
#   2. builds the small bootstrap disk image (privatevm-image in flake.nix) in
#      the mixos VM, unless --image gives one built elsewhere. Not on the
#      Mac's own Linux builder: its store is on the Mac's case-insensitive
#      filesystem, where the initrd build fails on names differing only in
#      case. A Lima VM has a real Linux filesystem
#   3. creates the VM in UTM around it: QEMU backend, GPU-accelerated display
#      in Retina mode, no shared folders
#   4. starts it and, through the QEMU guest agent, pushes in the password
#      hash and a copy of this repo (~/nixos-config in the VM). The VM then
#      builds the desktop from it and reboots into it (hosts/privatevm/
#      bootstrap.nix)
#
# Usage, from anywhere in this repo's checkout on the Mac:
#   hosts/privatevm/create-vm.sh [--image path/to/privatevm.qcow2]
# Environment: PRIVATEVM_CPUS (default 4), PRIVATEVM_MEMORY in MiB (8192),
# PRIVATEVM_BUILDER: the Lima VM to build the image in (default mixos).
set -euo pipefail

name=privatevm
cpus=${PRIVATEVM_CPUS:-4}
memory=${PRIVATEVM_MEMORY:-8192}
builder=${PRIVATEVM_BUILDER:-mixos}
utmctl=/Applications/UTM.app/Contents/MacOS/utmctl
repo=$(cd "$(dirname "$0")/../.." && pwd)
setup=/var/lib/privatevm-setup

die() { echo "create-vm: $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

image=
while (( $# )); do
  case $1 in
    --image) image=${2:?--image needs a path}; shift 2 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

[[ $(uname -s) == Darwin ]] || die "run this on the Mac, not in a VM"
[[ -x $utmctl ]] || die "UTM is not installed ($utmctl); nix-rebuild installs it"
command -v nix >/dev/null || die "nix not found"
[[ -z $image || -f $image ]] || die "no such image: $image"
if [[ -z $image ]]; then
  command -v limactl >/dev/null || die "limactl not found (Lima builds the image)"
  [[ $(limactl list "$builder" --format '{{.Status}}' 2>/dev/null) == Running ]] ||
    die "the Lima VM '$builder' that builds the image isn't running: start it, or pass --image"
fi
if "$utmctl" status "$name" >/dev/null 2>&1; then
  die "UTM already has a VM named $name. Delete it in UTM first to recreate it."
fi

step "Password for arne in $name (login and lock screen)"
read -rsp "Password: " pw; echo
read -rsp "Again: " pw2; echo
[[ -n $pw ]] || die "empty password"
[[ $pw == "$pw2" ]] || die "passwords differ"
hash=$(printf '%s' "$pw" |
  nix shell --inputs-from "$repo" nixpkgs#mkpasswd -c mkpasswd --method=yescrypt --stdin)
unset pw pw2
[[ $hash == '$'* ]] || die "hashing the password failed"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if [[ -n $image ]]; then
  cp "$image" "$tmp/$name.qcow2"
else
  step "Building the bootstrap disk image in $builder"
  # The checkout goes in over stdin (the VM mounts nothing from the Mac) and
  # is built as a path: flake, so uncommitted changes count. The out-link
  # keeps the image from garbage collection there, for the next run.
  # shellcheck disable=SC2016 # the $s expand in the VM, not here
  out=$(COPYFILE_DISABLE=1 tar -C "$repo" --exclude ./.git --exclude './result*' -czf - . |
    limactl shell --workdir / "$builder" -- bash -c '
      set -euo pipefail
      src=$(mktemp -d)
      tar -xzf - -C "$src"
      nix build --print-out-paths --out-link "$HOME/.cache/privatevm-image" \
        "path:$src#packages.aarch64-linux.privatevm-image"
      rm -rf "$src"
    ')
  limactl copy "$builder:$out/privatevm.qcow2" "$tmp/$name.qcow2"
fi
# UTM imports the disk into the VM's bundle; give it a writable copy, not the
# read-only store path.
chmod 644 "$tmp/$name.qcow2"

step "Creating the VM in UTM"
osascript - "$name" "$tmp/$name.qcow2" "$cpus" "$memory" <<'EOF'
on run argv
  set vmName to item 1 of argv
  set disk to POSIX file (item 2 of argv)
  tell application "UTM"
    make new virtual machine with properties {backend:qemu, configuration:{name:vmName, architecture:"aarch64", cpu cores:(item 3 of argv) as integer, memory:(item 4 of argv) as integer, hypervisor:true, uefi:true, directory share mode:none, drives:{{interface:virtio, source:disk}}}}
  end tell
end run
EOF

# A separate step, so that if this UTM's scripting can't set the display the
# VM still exists, and it's one setting to change by hand.
if ! osascript - "$name" <<'EOF'
on run argv
  tell application "UTM"
    set vm to virtual machine named (item 1 of argv)
    set config to configuration of vm
    set displays of config to {{hardware:"virtio-gpu-gl-pci", dynamic resolution:true, native resolution:true}}
    update configuration of vm with config
  end tell
end run
EOF
then
  echo "create-vm: couldn't set the display from a script. In UTM, edit $name →"
  echo "  Display: emulated display card virtio-gpu-gl-pci (GPU Supported), Retina Mode on."
  read -rp "Press Enter once that's done to start the VM. " _
fi

step "Starting $name"
"$utmctl" start "$name"

printf 'Waiting for its guest agent'
for _ in $(seq 120); do
  if "$utmctl" ip-address "$name" >/dev/null 2>&1; then echo; break; fi
  printf .; sleep 5
done
"$utmctl" ip-address "$name" >/dev/null 2>&1 ||
  die "the guest agent didn't answer within 10 minutes; is $name booting? (see its window)"

step "Copying in this repo and the password hash"
COPYFILE_DISABLE=1 tar -C "$repo" --exclude './result*' -czf - . |
  "$utmctl" file push "$name" "$setup/nixos-config.tar.gz"
printf '%s\n' "$hash" | "$utmctl" file push "$name" "$setup/password-hash"
printf '' | "$utmctl" file push "$name" "$setup/ready"

cat <<EOF

Done here. $name now builds its desktop: watch its window. It downloads
~3 GB, then reboots into the KDE login (log in as arne with the password you
chose). If it stops with an error instead, the log is in the VM:
  journalctl -u privatevm-install
Then, in the VM:
  - System Settings → Display & Monitor → Scale 200%
  - 1Password setup, as in README.md
  - rebuild with nix-rebuild (the repo is in ~/nixos-config)
EOF
