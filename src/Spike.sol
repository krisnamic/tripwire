// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";

// ponytail: throwaway day-1 spike to prove the loop on testnet; delete once Tripwire.sol works.
contract SpikeReactive is AbstractReactive {
    uint256 constant TRANSFER = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef;
    uint256 public immutable destChainId;
    address public dest;

    constructor(uint256 originChainId, address token, address wallet, uint256 destChainId_) payable {
        destChainId = destChainId_;
        SYSTEM.subscribe(originChainId, token, TRANSFER, uint256(uint160(wallet)), REACTIVE_IGNORE, REACTIVE_IGNORE);
    }

    function setDest(address dest_) external {
        dest = dest_;
    }

    function react(LogRecord calldata log_) external onlySystem {
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0(
                destChainId, dest, 1_000_000, abi.encodeCall(SpikeCounter.hit, (address(0), log_.txHash))
            )
        );
    }
}

contract SpikeCounter is AbstractCallback {
    uint256 public hits;

    event Hit(uint256 indexed originTxHash);

    constructor(IPayable proxy, address reactive) payable AbstractCallback(proxy, reactive) {}

    function hit(address reactive, uint256 originTxHash) external onlyServiceProvider onlyCallbackSender(reactive) {
        hits++;
        emit Hit(originTxHash);
    }
}
