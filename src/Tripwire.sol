// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";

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

    function react(LogRecord calldata log_) external onlySystem {}
}
