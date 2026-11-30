// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {Vault} from "./Vault.sol";

contract Tripwire is AbstractReactive {
    struct Dest {
        uint256 chainId;
        address addr;
    }

    uint256 constant TRANSFER_TOPIC = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef;

    address public immutable owner;
    uint256 public immutable originChainId;
    address public immutable wallet;
    bool public armed = true;
    mapping(address token => uint256) public threshold;
    mapping(address to => bool) public allowed;
    Dest[] public vaults;

    event Tripped(address indexed token, address indexed to, uint256 amount, uint256 originTxHash);

    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(uint256 originChainId_, address wallet_) payable {
        owner = msg.sender;
        originChainId = originChainId_;
        wallet = wallet_;
    }

    function watch(address token, uint256 threshold_) external onlyOwner {
        require(threshold_ != 0, "zero threshold");
        if (threshold[token] == 0) {
            SYSTEM.subscribe(
                originChainId, token, TRANSFER_TOPIC, uint256(uint160(wallet)), REACTIVE_IGNORE, REACTIVE_IGNORE
            );
        }
        threshold[token] = threshold_;
    }

    function setAllowed(address to, bool ok) external onlyOwner {
        allowed[to] = ok;
    }

    function addVault(uint256 chainId, address vault) external onlyOwner {
        vaults.push(Dest(chainId, vault));
    }

    function setArmed(bool armed_) external onlyOwner {
        armed = armed_;
    }

    // Non-matches return instead of reverting: reverted react calls are still billed.
    function react(LogRecord calldata log_) external onlySystem {
        if (!armed) return;
        // ERC-721 Transfer shares topic0 but carries no data.
        if (log_.data.length != 32) return;
        if (log_.chainId != originChainId || log_.topic1 != uint256(uint160(wallet))) return;
        address token = log_.contractAddress;
        uint256 min = threshold[token];
        if (min == 0) return;
        uint256 amount = abi.decode(log_.data, (uint256));
        if (amount < min) return;
        address to = address(uint160(log_.topic2));
        if (allowed[to]) return;

        armed = false;
        emit Tripped(token, to, amount, log_.txHash);
        for (uint256 i; i < vaults.length; i++) {
            Dest memory v = vaults[i];
            SYSTEM.requestCallbackV_1_0(
                ISystemContract.CallbackConfiguration_V_1_0(
                    v.chainId, v.addr, 1_000_000, abi.encodeCall(Vault.sweep, (address(0), log_.txHash))
                )
            );
        }
    }
}
