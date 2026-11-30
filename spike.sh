#!/usr/bin/env bash
# Day-1 spike: MockToken transfer on Base Sepolia -> SpikeReactive on Lasna -> SpikeCounter.hit on Unichain Sepolia.
# Usage: ./spike.sh [keystore-account]   (default: tripwire)
set -euo pipefail
ACCOUNT=${1:-tripwire}
BASE=https://sepolia.base.org
UNI=https://sepolia.unichain.org
LASNA=https://lasna-rpc.rnk.dev/
UNI_PROXY=0x775c9B990ADe401060B78D0e98684eEf8d2466C1

read -rsp "Keystore password for '$ACCOUNT': " PW; echo
K=(--account "$ACCOUNT" --password "$PW")
WALLET=$(cast wallet address "${K[@]}")
echo "wallet   $WALLET"
for r in $BASE $UNI $LASNA; do echo "balance  $(cast from-wei "$(cast balance "$WALLET" --rpc-url $r)") on $r"; done

if [ "$(cast balance "$WALLET" --rpc-url $LASNA)" -lt 250000000000000000 ]; then
  echo "converting 0.0028 Base Sepolia ETH to 0.28 lREACT..."
  cast send 0x2afaFD298b23b62760711756088F75B7409f5967 --value 0.0028ether --rpc-url $BASE "${K[@]}" >/dev/null
  for _ in $(seq 60); do [ "$(cast balance "$WALLET" --rpc-url $LASNA)" -ge 250000000000000000 ] && break; sleep 2; done
  echo "balance  $(cast from-wei "$(cast balance "$WALLET" --rpc-url $LASNA)") lREACT"
fi

deploy() { forge create --broadcast --json --rpc-url "$1" "${K[@]}" "${@:2}" | jq -r .deployedTo; }

TOKEN=$(deploy $BASE src/MockToken.sol:MockToken);                                   echo "token    $TOKEN (Base Sepolia)"
REACTIVE=$(deploy $LASNA src/Spike.sol:SpikeReactive --value 0.1ether \
  --constructor-args 84532 "$TOKEN" "$WALLET" 1301);                                 echo "reactive $REACTIVE (Lasna)"
COUNTER=$(deploy $UNI src/Spike.sol:SpikeCounter --value 0.003ether \
  --constructor-args $UNI_PROXY "$REACTIVE");                                        echo "counter  $COUNTER (Unichain Sepolia)"

cast send "$REACTIVE" "setDest(address)" "$COUNTER" --rpc-url $LASNA "${K[@]}" >/dev/null
cast send "$TOKEN" "mint(address,uint256)" "$WALLET" 1000ether --rpc-url $BASE "${K[@]}" >/dev/null
ORIGIN=$(cast send "$TOKEN" "transfer(address,uint256)" 0x000000000000000000000000000000000000dEaD 1ether \
  --rpc-url $BASE "${K[@]}" --json | jq -r .transactionHash)
START=$(date +%s)
echo "origin   $ORIGIN"

for _ in $(seq 120); do
  HITS=$(cast call "$COUNTER" "hits()(uint256)" --rpc-url $UNI)
  if [ "$HITS" != 0 ]; then echo "CALLBACK LANDED after ~$(( $(date +%s) - START ))s"; break; fi
  sleep 1
done
[ "$HITS" != 0 ] || echo "NO CALLBACK after 120s. Look up the origin tx on https://lasna.reactscan.net/"
echo "debt     reactive=$(cast call 0x8888888888888888888888888888888888888888 "debt(address)(uint256)" "$REACTIVE" --rpc-url $LASNA) counter=$(cast call $UNI_PROXY "debt(address)(uint256)" "$COUNTER" --rpc-url $UNI)"
echo "left     counter balance $(cast from-wei "$(cast balance "$COUNTER" --rpc-url $UNI)") ETH"
