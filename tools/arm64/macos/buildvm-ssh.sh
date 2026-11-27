#!/bin/sh
#
# buildvm-ssh.sh [command]
#
# Runs a command (or a shell) as root on the build VM started by
# start-buildvm.sh. The VM dir is ./buildvm, or BUILDVM_DIR.
#
V=$(cd "${BUILDVM_DIR:-buildvm}" && pwd) || exit 1
exec ssh -p 2222 -i "${V}/id_ed25519" \
    -o UserKnownHostsFile="${V}/known_hosts" \
    -o StrictHostKeyChecking=accept-new \
    -o ServerAliveInterval=30 -o LogLevel=ERROR \
    root@127.0.0.1 "$@"
