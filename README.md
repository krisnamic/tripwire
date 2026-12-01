# Tripwire

A leaked key drains every chain you use. Tripwire limits the loss to one.

You keep funds in a small vault contract on each chain. A reactive contract on Reactive Network watches your wallet on one chain. When a large token transfer leaves that wallet for an address you haven't allowlisted, Tripwire sweeps every vault on the other chains to your cold address. Nobody has to be awake, and no bot or server runs anywhere.

Built for the Reactive Omni Buildathon, "Set It and Forget It" track.

## How it works

```
Base Sepolia              Reactive Lasna                 Unichain Sepolia
wallet --Transfer-->      Tripwire.react()  --callback-->  Vault.sweep() --> cold address
                              |
                              |                          Ethereum Sepolia
                              +-------------callback-->  Vault.sweep() --> cold address
```

1. `Tripwire` subscribes to `Transfer` events of each watched token where the sender is your wallet.
2. Reactive Network calls `react()` with each matching log. Tripwire trips when it is armed, the amount is at or above that token's threshold, and the recipient is off the allowlist.
3. On a trip it disarms itself, emits `Tripped`, and requests one callback per vault.
4. Each `Vault` accepts `sweep()` from the Reactive callback proxy alone, and only when the request came from your Tripwire. It sends the full balance of each listed token to the cold address fixed at deployment.

Contracts use the Omni API from [`reactive-lib-omni`](https://github.com/Reactive-Network/reactive-lib-omni).

| File | Purpose |
|---|---|
| [`src/Tripwire.sol`](src/Tripwire.sol) | Reactive contract: `watch`, `setAllowed`, `addVault`, `setArmed`, `react` |
| [`src/Vault.sol`](src/Vault.sol) | Destination contract: `sweep` on callback, `withdraw` for the owner |
| [`src/MockToken.sol`](src/MockToken.sol) | Demo ERC-20 with a public mint |
| [`test/Tripwire.t.sol`](test/Tripwire.t.sol) | Three offline tests |
| [`web/index.html`](web/index.html) | Static monitor page with a live timeline |

## Live deployment

[`deployments.json`](deployments.json) holds every address and RPC URL.

| Contract | Chain | Address |
|---|---|---|
| Tripwire | Reactive Lasna (5318007) | `0x4b2744c4f9F3006dAf1e1a24E35Da7484c6A0a04` |
| Watched token (tUSD) | Base Sepolia (84532) | `0x032c92899731aE7d6F7B3DD5E31cd75279c6aD96` |
| Vault | Unichain Sepolia (1301) | `0x91B7a8eeaFf12be9D7F224d8C549C9F55aD7A7Aa` |
| Vault | Ethereum Sepolia (11155111) | `0xc1E883B6DE36F1baf1e268DaFEbEfdAb2A4Ff1A1` |
| Watched wallet | Base Sepolia | `0xA214E5ED8F4a6B151922Df94EA55954e090053b1` |
| Cold address | both destinations | `0xF9b65b31A9b016c5712037767DA63FA07bBb7d91` |

## The loop on-chain

Four full runs. In each, the wallet sent 500 tUSD to `0x…dEaD` with a 100 tUSD threshold, and both vaults sent their 1,000 tUSD to the cold address.

**Run 1** (seconds from block timestamps)

| Step | Chain | Seconds | Transaction |
|---|---|---|---|
| Transfer out | Base Sepolia | 0 | [`0x4792e49d…`](https://sepolia.basescan.org/tx/0x4792e49dcf02c5356e3467703b605d9e0cc1253241de7a0b8da8d48fe1acc1ca) |
| Tripwire reacted | Lasna | under 1 | [`0x77b76a2d…`](https://lasna.reactscan.net/tx/0x77b76a2d82cd0c8d418e63bb161ee082b85fa66afe9250f3a1a38bac8c53d4ed) |
| Vault swept | Unichain Sepolia | 3 | [`0x0eb52970…`](https://sepolia.uniscan.xyz/tx/0x0eb529708193b7ab0388c88a9f1e55ae2d0eb84139e7c19f2ef38447db32bb2b) |
| Vault swept | Ethereum Sepolia | 6 | [`0x94c2d17d…`](https://sepolia.etherscan.io/tx/0x94c2d17d9e73a5cf5926d03e8861f1728e6c5483ad89ca9dd04a50ef5febbda9) |

**Run 2** (seconds as the monitor page saw them, after a re-arm)

| Step | Chain | Seconds | Transaction |
|---|---|---|---|
| Transfer out | Base Sepolia | 0 | [`0x9d849ef1…`](https://sepolia.basescan.org/tx/0x9d849ef14df0e138823b9da341592f5d97be2fd8f27ed4d65587c4c980aa44ed) |
| Tripwire reacted | Lasna | 2.6 | [`0x82673d92…`](https://lasna.reactscan.net/tx/0x82673d921fab57944e8bfa079a66ea306a0183ef5e02176c40c9a1772bb34411) |
| Vault swept | Unichain Sepolia | 5.9 | [`0x11a2fc68…`](https://sepolia.uniscan.xyz/tx/0x11a2fc688540eb71109bdf2df0d708f5e52ee875c548839622bc570af44638ee) |
| Vault swept | Ethereum Sepolia | 20.1 | [`0x83364f85…`](https://sepolia.etherscan.io/tx/0x83364f856fde34ca985204ea0b4bcc6ef500dea30c77151edfa5033ff838eb95) |

**Run 3** (page timing; the wallet first sent 500 tUSD to the allowlisted cold address, which tripped nothing)

| Step | Chain | Seconds | Transaction |
|---|---|---|---|
| Transfer out | Base Sepolia | 0 | [`0x2dcf1c7c…`](https://sepolia.basescan.org/tx/0x2dcf1c7cb3daa2d5d141d16eec95249e8b7360740e56f205cc5c721cbca2a6bc) |
| Tripwire reacted | Lasna | 2.2 | [`0xf3ede154…`](https://lasna.reactscan.net/tx/0xf3ede1549f2090c4369f13ec6866dfcb5630438f619e7f94abf3f247e88d9a82) |
| Vault swept | Unichain Sepolia | 4.0 | [`0x3ee439f6…`](https://sepolia.uniscan.xyz/tx/0x3ee439f6de34dd2ec7bd1b681f8da343d1ab281607e51a1d829f7796b725c472) |
| Vault swept | Ethereum Sepolia | 6.0 | [`0x93134d43…`](https://sepolia.etherscan.io/tx/0x93134d43e19140d9bde9087c5782c263f14821a3b1c922ed908e44bd2338de5a) |

**Run 4** (page timing, same allowlisted transfer first; the page saw the transfer and the reaction in one poll)

| Step | Chain | Seconds | Transaction |
|---|---|---|---|
| Transfer out | Base Sepolia | 0 | [`0x370e8133…`](https://sepolia.basescan.org/tx/0x370e813370bf94d5d9c4c340ebc44c8352e6da1f21bb63755d3bae6ea1848e18) |
| Tripwire reacted | Lasna | 0.0 | [`0xa89cf641…`](https://lasna.reactscan.net/tx/0xa89cf641bd00a65e0372048638f70aac215af77a43ae6585ce81fd4580dbec05) |
| Vault swept | Unichain Sepolia | 1.8 | [`0x648a0de5…`](https://sepolia.uniscan.xyz/tx/0x648a0de52bdfea53a019973d1f04bd895c26fecafad3d1a98169ef201cea2f22) |
| Vault swept | Ethereum Sepolia | 12.2 | [`0xfee1bb17…`](https://sepolia.etherscan.io/tx/0xfee1bb176c7aff55f56f8d0c84314ff24012c7af7c97acb1288e812a0ab83cfb) |

Unichain lands in 2 to 6 seconds. Ethereum Sepolia has 12-second blocks, and its sweep took between 6 and 20 seconds.

Each trip cost about 0.016 lREACT on Lasna. A transfer that Tripwire ignores still costs about 0.012 lREACT, because Reactive Network bills each `react()` call. Each vault paid its own callback fee, about 0.0000002 ETH.

## Limits

- Tripwire reacts to the first theft and cannot stop it. Funds on the watched chain are gone; funds on the other chains move to cold storage.
- The vault owner can withdraw. If the vault owner is the leaked wallet, a thief who knows about the vault can race the sweep. Sweep time is the window: seconds on Unichain, up to a block or two on Ethereum.
- Deploy Tripwire from a different key than the watched wallet. Otherwise the thief can call `setArmed(false)` first. This demo uses one key for both.
- Vaults hold ERC-20 tokens and do not sweep native ETH, because the vault's ETH pays callback fees. Hold WETH.
- A listed token whose `balanceOf` reverts blocks that vault's sweep. List tokens you trust.
- A trip disarms Tripwire until the owner calls `setArmed(true)`. One trip requests one callback per vault, and the 900,000 gas cap on reactive transactions allows about six vaults.
- A vault that runs out of ETH for callback fees goes into debt and Reactive Network stops delivering to it. Keep it funded.

## Run it

Requires [Foundry](https://book.getfoundry.sh/) and `jq`.

```bash
forge test -vv
```

To watch the live deployment, serve the repo and open `http://localhost:8000/web/`:

```bash
python3 -m http.server 8000
```

To deploy your own, import a funded test key into a Foundry keystore named `tripwire`, then:

```bash
COLD=0xYourColdAddress ./deploy.sh
```

The wallet needs test ETH on Base Sepolia, Unichain Sepolia and Ethereum Sepolia. The script converts Base Sepolia ETH to lREACT through the Reactive faucet and writes `deployments.json`.

```bash
./trip.sh
```

`trip.sh` sends 500 tUSD out of the wallet and times each sweep. `rearm.sh` refills the vaults and re-arms Tripwire. `ALLOW=0x… ./rearm.sh` also allowlists an address, and `TO=0x… ./trip.sh` then shows a transfer that trips nothing.

`src/Spike.sol` and `spike.sh` are the day-one feasibility check, kept for reference.
