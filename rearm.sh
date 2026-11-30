#!/usr/bin/env bash
# Refills each vault with 1000 tUSD, gives the wallet 500 for the next trip and re-arms Tripwire after a trip. Reads deployments.json.
# Usage: [ALLOW=0x...] [ACCOUNT=tripwire] ./rearm.sh   (ALLOW adds an address to the allowlist)
set -euo pipefail
ACCOUNT=${ACCOUNT:-tripwire}
D=deployments.json
L=$(jq -r .lasnaRpc $D)
T=$(jq -r .tripwire $D)
read -rsp "Keystore password for '$ACCOUNT': " PW; echo
exec > >(tee rearm.log) 2>&1
K=(--account "$ACCOUNT" --password "$PW")
cast send "$(jq -r .origin.token $D)" "mint(address,uint256)" "$(jq -r .wallet $D)" 500ether --rpc-url "$(jq -r .origin.rpc $D)" "${K[@]}" >/dev/null
while read -r v; do
  cast send "$(jq -r .token <<<"$v")" "mint(address,uint256)" "$(jq -r .vault <<<"$v")" 1000ether --rpc-url "$(jq -r .rpc <<<"$v")" "${K[@]}" >/dev/null
  echo "refilled $(jq -r .name <<<"$v")"
done < <(jq -c '.vaults[]' $D)
if [ -n "${ALLOW:-}" ]; then
  cast send "$T" "setAllowed(address,bool)" "$ALLOW" true --rpc-url $L "${K[@]}" >/dev/null
  echo "allowed  $ALLOW"; sleep 5
fi
cast send "$T" "setArmed(bool)" true --rpc-url $L "${K[@]}" >/dev/null
sleep 3
echo "armed    $(cast call "$T" "armed()(bool)" --rpc-url $L)"
echo "balance  $(cast balance "$T" --rpc-url $L -e) lREACT"
