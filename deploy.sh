#!/usr/bin/env bash
# Deploys Tripwire (Lasna), a demo token on Base Sepolia (origin) and a funded vault per destination.
# Usage: COLD=0x... [DESTS="uni eth"] [ACCOUNT=tripwire] ./deploy.sh      writes deployments.json
# After a failed run, pass TOKEN=0x... and TRIPWIRE=0x... from its output to skip those two. Vaults already
# deployed are deployed again and registered again, so prefer finishing by hand with cast (see deploy.log).
set -euo pipefail
: "${COLD:?set COLD to the address the vaults sweep to}"
ACCOUNT=${ACCOUNT:-tripwire}
DESTS=${DESTS:-"uni eth"}
BASE=https://sepolia.base.org
LASNA=https://lasna-rpc.rnk.dev/
LREACT_FAUCET=0x2afaFD298b23b62760711756088F75B7409f5967
THRESHOLD=100ether

rpc()   { case $1 in uni) echo https://sepolia.unichain.org;; eth) echo https://ethereum-sepolia-rpc.publicnode.com;; esac; }
chain() { case $1 in uni) echo 1301;; eth) echo 11155111;; esac; }
proxy() { case $1 in uni) echo 0x775c9B990ADe401060B78D0e98684eEf8d2466C1;; eth) echo 0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4;; esac; }

read -rsp "Keystore password for '$ACCOUNT': " PW; echo
K=(--account "$ACCOUNT" --password "$PW")
WALLET=$(cast wallet address "${K[@]}")
exec > >(tee deploy.log) 2>&1
echo "wallet   $WALLET"

# Public RPCs serve a stale nonce right after a transaction, so pause after each one.
# No retries: a retry after a broadcast that did land would send the transaction twice.
deploy() { forge create --broadcast --json --rpc-url "$1" "${K[@]}" "${@:2}" | jq -r .deployedTo; sleep 6; }
send()   { cast send --rpc-url "$1" "${K[@]}" "${@:2}" >/dev/null; sleep 6; }

# Lasna gas is 100 gwei and the node wants gas limit x price + value up front: 0.287 lREACT for the deploy alone.
NEED=330000000000000000
[ -n "${TRIPWIRE:-}" ] && NEED=60000000000000000
HAVE=$(cast balance "$WALLET" --rpc-url $LASNA)
if [ "$HAVE" -lt $NEED ]; then
  ETH=$(( (NEED - HAVE) / 100 + 100000000000000 ))
  echo "converting $(cast from-wei $ETH) Base Sepolia ETH to lREACT..."
  send $BASE $LREACT_FAUCET --value $ETH
  for _ in $(seq 60); do [ "$(cast balance "$WALLET" --rpc-url $LASNA)" -ge $NEED ] && break; sleep 2; done
fi

if [ -z "${TOKEN:-}" ]; then
  TOKEN=$(deploy $BASE src/MockToken.sol:MockToken)
  send $BASE "$TOKEN" "mint(address,uint256)" "$WALLET" 1000ether
fi
echo "token    $TOKEN (Base Sepolia)"
TRIPWIRE=${TRIPWIRE:-$(deploy $LASNA src/Tripwire.sol:Tripwire --value 0.05ether --constructor-args 84532 "$WALLET")}; echo "tripwire $TRIPWIRE (Lasna)"

VAULTS=()
for d in $DESTS; do
  R=$(rpc "$d")
  T=$(deploy "$R" src/MockToken.sol:MockToken)
  V=$(deploy "$R" src/Vault.sol:Vault --value 0.0005ether --constructor-args "$(proxy "$d")" "$TRIPWIRE" "$WALLET" "$COLD" "[$T]")
  send "$R" "$T" "mint(address,uint256)" "$V" 1000ether
  send $LASNA "$TRIPWIRE" "addVault(uint256,address)" "$(chain "$d")" "$V"
  echo "vault    $V token $T ($d)"
  VAULTS+=("{\"name\":\"$d\",\"chainId\":$(chain "$d"),\"rpc\":\"$R\",\"vault\":\"$V\",\"token\":\"$T\"}")
done

send $LASNA "$TRIPWIRE" "watch(address,uint256)" "$TOKEN" $THRESHOLD
echo "armed    watching $TOKEN for transfers of 100+ tUSD out of $WALLET"

jq -n --arg wallet "$WALLET" --arg cold "$COLD" --arg token "$TOKEN" --arg tripwire "$TRIPWIRE" \
  --argjson vaults "[$(IFS=,; echo "${VAULTS[*]}")]" \
  '{wallet:$wallet, cold:$cold, origin:{chainId:84532, rpc:"https://sepolia.base.org", token:$token}, tripwire:$tripwire, lasnaRpc:"https://lasna-rpc.rnk.dev/", vaults:$vaults}' > deployments.json
echo "wrote deployments.json"
