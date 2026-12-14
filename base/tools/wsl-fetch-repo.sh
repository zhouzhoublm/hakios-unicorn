#!/bin/bash
# Fetch a GitHub repository as a zip, retrying both branches, and unpack it as <name>.
#
# The proxy is intermittent here and git clone fails on TLS mid-handshake while codeload's zip
# usually gets through, so the zip is the reliable route.
set -u
OWNER=${1:?usage: fetch-repo.sh owner name [destdir]}
NAME=${2:?}
DST=${3:-/root/work}
cd "$DST" || exit 1

rm -rf "ue.zip" "$NAME" "$NAME-main" "$NAME-master"
for branch in master main; do
    for try in 1 2 3; do
        if curl -sL --retry 2 --connect-timeout 25 --max-time 240 -o ue.zip \
            "https://codeload.github.com/$OWNER/$NAME/zip/refs/heads/$branch" && [ -s ue.zip ]; then
            if unzip -tq ue.zip >/dev/null 2>&1; then
                echo "fetched $OWNER/$NAME ($branch) $(stat -c %s ue.zip) bytes"
                unzip -q -o ue.zip
                for d in "$NAME-$branch"; do
                    [ -d "$d" ] && mv "$d" "$NAME"
                done
                rm -f ue.zip
                ls "$NAME" | head -10
                exit 0
            fi
        fi
        sleep 4
    done
done
echo "fetch-repo.sh: could not fetch $OWNER/$NAME" >&2
exit 1
