#!/bin/bash
# Build targets for a release with kas.  Usage: build.sh [--update] <release> [target...]
# --update makes kas fetch new upstream commits for the floating refs before building.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"

die() { echo "build.sh: $*" >&2; exit 2; }

update=()
if [ "${1:-}" = "--update" ]; then update=(--update); shift; fi
[ $# -ge 1 ] || die "usage: build.sh [--update] <release> [target...]"
release="$1"; shift
[ -f "kas/$release.yml" ] || die "unknown release '$release' (no kas/$release.yml)"

[ -f ./local.env ] || die "local.env not found; copy local.env.example to local.env and edit it"
. ./local.env
for v in DL_DIR SSTATE_DIR WORK_ROOT; do
    [ -n "${!v:-}" ] || die "$v is not set in local.env"
done
for t in "$@"; do
    grep -qE "^$t([[:space:]]|\$)" all-targets.txt || die "unknown target '$t' (not in all-targets.txt)"
done

# Optional caps in local.env (e.g. on a host with flaky RAM); default to the CPU count.
BB_NUMBER_THREADS="${BB_NUMBER_THREADS:-$(nproc)}"
PARALLEL_MAKE="${PARALLEL_MAKE:--j$(nproc)}"

KAS_COMMUNITY_DIR="$here"
export DL_DIR SSTATE_DIR LOCAL_FILES_DIR BB_NUMBER_THREADS PARALLEL_MAKE KAS_COMMUNITY_DIR
export KAS_WORK_DIR="$WORK_ROOT/$release"
logdir="$KAS_WORK_DIR/logs/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$logdir"
failed=0
summary=""

while read -r machine overlay _ <&3; do
    case "$machine" in ''|'#'*) continue;; esac
    if [ $# -gt 0 ]; then
        case " $* " in *" $machine "*) ;; *) continue;; esac
    fi
    cfg="kas/$release.yml"
    [ "$overlay" != "-" ] && cfg="$cfg:kas/overlays/$overlay.yml"
    log="$logdir/$machine.log"
    # The image under test must be built with the testimage overlay (login features).
    case "$machine" in qemu*) cfg="$cfg:kas/testimage.yml";; esac
    # Optional real lab files (wifi credentials etc.) instead of the placeholders.
    [ -n "${LOCAL_FILES_DIR:-}" ] && cfg="$cfg:kas/local-files.yml"
    KAS_MACHINE="$machine" kas build "${update[@]}" "$cfg" 2>&1 | tee "$log"
    if [ "${PIPESTATUS[0]}" -ne 0 ]; then
        failed=1
        summary+="FAIL  $machine  build  $log"$'\n'
        continue
    fi
    # Ask BitBake where this machine's images go: meta-ti, for one, moves them out of tmp/deploy.
    # A build can also succeed without writing images if that directory was removed after an
    # earlier run, because BitBake's stamps then say the image tasks are done.
    deploy="$(KAS_MACHINE="$machine" kas shell "$cfg" -c 'bitbake-getvar --value DEPLOY_DIR_IMAGE' 2>>"$log" | tail -n 1)"
    if [ -z "$deploy" ] || [ ! -d "$deploy" ]; then
        failed=1
        summary+="FAIL  $machine  no-images  $log"$'\n'
        continue
    fi
    # Record the exact layer revisions next to this machine's images.
    manifest="$deploy/build-manifest.json"
    dump="$(mktemp)"
    if ! KAS_MACHINE="$machine" kas dump --resolve-refs --resolve-local --format json "$cfg" >"$dump" 2>>"$log" \
        || ! python3 "$here/scripts/build-manifest.py" "$release" "$machine" "$manifest" <"$dump" >>"$log" 2>&1; then
        rm -f "$dump"
        failed=1
        summary+="FAIL  $machine  manifest  $log"$'\n'
        continue
    fi
    rm -f "$dump"
    # Boot-test QEMU targets only; hardware targets cannot be booted here.
    case "$machine" in
    qemu*)
        KAS_MACHINE="$machine" kas build --task testimage "$cfg" 2>&1 | tee -a "$log"
        if [ "${PIPESTATUS[0]}" -ne 0 ]; then
            failed=1
            summary+="FAIL  $machine  boot-test  $log"$'\n'
            continue
        fi
        ;;
    esac
    summary+="PASS  $machine"$'\n'
done 3< all-targets.txt
echo; echo "== Summary =="; printf "%s" "$summary"
exit "$failed"
