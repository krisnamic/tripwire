// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

contract Vault is AbstractCallback {
    address public immutable owner;
    address public immutable cold;
    address[] public tokens;

    event Swept(uint256 indexed originTxHash, address indexed token, uint256 amount);

    constructor(IPayable proxy_, address tripwire_, address owner_, address cold_, address[] memory tokens_)
        payable
        AbstractCallback(proxy_, tripwire_)
    {
        owner = owner_;
        cold = cold_;
        tokens = tokens_;
    }

    function sweep(address tripwire_, uint256 originTxHash) external onlyServiceProvider onlyCallbackSender(tripwire_) {
        for (uint256 i; i < tokens.length; i++) {
            address token = tokens[i];
            uint256 bal = IERC20(token).balanceOf(address(this));
            if (bal == 0) continue;
            // A failing transfer must not block the rest of the sweep.
            (bool ok,) = token.call(abi.encodeWithSelector(IERC20.transfer.selector, cold, bal));
            if (ok) emit Swept(originTxHash, token, bal);
        }
    }

    function withdraw(address token, uint256 amount) external {
        require(msg.sender == owner, "not owner");
        (bool ok,) = token.call(abi.encodeWithSelector(IERC20.transfer.selector, owner, amount));
        require(ok, "transfer failed");
    }
}
