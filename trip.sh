#!/usr/bin/env bash
# Sends a 500 tUSD transfer out of the watched wallet and times each vault's sweep. Reads deployments.json.
# Usage: [TO=0x...] [ACCOUNT=tripwire] ./trip.sh
set -euo pipefail
ACCOUNT=${ACCOUNT:-tripwire}
TO=${TO:-0x000000000000000000000000000000000000dEaD}
D=deployments.json
while read -r v; do
  [ "$(cast call "$(jq -r .token <<<"$v")" "balanceOf(address)(uint256)" "$(jq -r .vault <<<"$v")" --rpc-url "$(jq -r .rpc <<<"$v")" | cut -d' ' -f1)" != 0 ] || { echo "vault $(jq -r .name <<<"$v") is empty: run ./rearm.sh first"; exit 1; }
done < <(jq -c '.vaults[]' $D)
read -rsp "Keystore password for '$ACCOUNT': " PW; echo
exec > >(tee trip.log) 2>&1
ORIGIN=$(cast send "$(jq -r .origin.token $D)" "transfer(address,uint256)" "$TO" 500ether \
  --rpc-url "$(jq -r .origin.rpc $D)" --account "$ACCOUNT" --password "$PW" --json | jq -r .transactionHash)
START=$(date +%s)
echo "origin   $ORIGIN"
PENDING=$(jq -c '.vaults[]' $D)
for _ in $(seq 180); do
  LEFT=
  while read -r v; do
    [ -z "$v" ] && continue
    BAL=$(cast call "$(jq -r .token <<<"$v")" "balanceOf(address)(uint256)" "$(jq -r .vault <<<"$v")" --rpc-url "$(jq -r .rpc <<<"$v")" | cut -d' ' -f1)
    if [ "$BAL" = 0 ]; then echo "swept    $(jq -r .name <<<"$v") after ~$(( $(date +%s) - START ))s"; else LEFT+="$v"$'\n'; fi
  done <<<"$PENDING"
  PENDING=$LEFT
  [ -z "$PENDING" ] && break
  sleep 1
done
[ -z "$PENDING" ] || echo "NOT SWEPT after 180s: $(jq -r .name <<<"$PENDING" | tr '\n' ' ')"
echo "cold     $(jq -r .cold $D)"
