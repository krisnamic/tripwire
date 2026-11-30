// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {AbstractPayer} from "@reactive/src/base/AbstractPayer.sol";
import {AbstractCallback} from "@reactive/src/base/AbstractCallback.sol";
import {Tripwire} from "../src/Tripwire.sol";
import {Vault} from "../src/Vault.sol";
import {MockToken} from "../src/MockToken.sol";

contract SystemStub {
    struct Subscription {
        uint256 chainId;
        address contractAddress;
        uint256 topic0;
        uint256 topic1;
        uint256 topic2;
        uint256 topic3;
    }

    Subscription[] public subscriptions;
    ISystemContract.CallbackConfiguration_V_1_0[] public callbacks;

    function subscribe(uint256 chainId, address contractAddress, uint256 t0, uint256 t1, uint256 t2, uint256 t3)
        external
    {
        subscriptions.push(Subscription(chainId, contractAddress, t0, t1, t2, t3));
    }

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 memory config) external {
        callbacks.push(config);
    }

    function subscriptionCount() external view returns (uint256) {
        return subscriptions.length;
    }

    function callbackCount() external view returns (uint256) {
        return callbacks.length;
    }

    function debt(address) external pure returns (uint256) {
        return 0;
    }

    receive() external payable {}
}

contract TripwireTest is Test {
    address constant SYSTEM_ADDRESS = 0x8888888888888888888888888888888888888888;
    uint256 constant TRANSFER_TOPIC = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef;
    uint256 constant REACTIVE_IGNORE = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;
    uint256 constant ORIGIN = 11155111;
    uint256 constant CHAIN_A = 84532;
    uint256 constant CHAIN_B = 421614;
    uint256 constant THRESHOLD = 100e18;

    SystemStub system = SystemStub(payable(SYSTEM_ADDRESS));
    address wallet = makeAddr("wallet");
    address proxy = makeAddr("proxy");
    address cold = makeAddr("cold");
    address thief = makeAddr("thief");
    address friend = makeAddr("friend");
    address stranger = makeAddr("stranger");

    MockToken token;
    Tripwire tripwire;
    Vault vaultA;
    Vault vaultB;

    function setUp() public {
        vm.etch(SYSTEM_ADDRESS, address(new SystemStub()).code);
        token = new MockToken();
        tripwire = new Tripwire(ORIGIN, wallet);

        address[] memory tokens = new address[](1);
        tokens[0] = address(token);
        vaultA = new Vault(IPayable(payable(proxy)), address(tripwire), address(this), cold, tokens);
        vaultB = new Vault(IPayable(payable(proxy)), address(tripwire), address(this), cold, tokens);
        token.mint(address(vaultA), 700e18);
        token.mint(address(vaultB), 300e18);

        tripwire.watch(address(token), THRESHOLD);
        tripwire.addVault(CHAIN_A, address(vaultA));
        tripwire.addVault(CHAIN_B, address(vaultB));
    }

    function _log(address to, uint256 amount) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chainId: ORIGIN,
            contractAddress: address(token),
            topic0: TRANSFER_TOPIC,
            topic1: uint256(uint160(wallet)),
            topic2: uint256(uint160(to)),
            topic3: 0,
            data: abi.encode(amount),
            blockNumber: 1,
            opCode: 3,
            blockHash: 2,
            txHash: 0xabc,
            logIndex: 0
        });
    }

    function _react(IReactive.LogRecord memory log_) internal {
        vm.prank(SYSTEM_ADDRESS);
        tripwire.react(log_);
    }

    function _deliver(uint256 i) internal {
        (, address recipient,, bytes memory payload) = system.callbacks(i);
        address sender = address(tripwire);
        assembly {
            mstore(add(payload, 36), sender)
        }
        vm.prank(proxy);
        (bool ok,) = recipient.call(payload);
        assertTrue(ok);
    }

    function test_tripSweepsAllVaults() public {
        assertEq(system.subscriptionCount(), 1);
        (uint256 chainId, address contractAddress, uint256 t0, uint256 t1, uint256 t2, uint256 t3) =
            system.subscriptions(0);
        assertEq(chainId, ORIGIN);
        assertEq(contractAddress, address(token));
        assertEq(t0, TRANSFER_TOPIC);
        assertEq(t1, uint256(uint160(wallet)));
        assertEq(t2, REACTIVE_IGNORE);
        assertEq(t3, REACTIVE_IGNORE);

        tripwire.watch(address(token), THRESHOLD + 1);
        assertEq(system.subscriptionCount(), 1);
        assertEq(tripwire.threshold(address(token)), THRESHOLD + 1);

        _react(_log(thief, THRESHOLD + 1));

        assertEq(system.callbackCount(), 2);
        (uint256 chainA, address recipientA, uint64 gasLimit,) = system.callbacks(0);
        (uint256 chainB, address recipientB,,) = system.callbacks(1);
        assertEq(chainA, CHAIN_A);
        assertEq(recipientA, address(vaultA));
        assertEq(gasLimit, 1_000_000);
        assertEq(chainB, CHAIN_B);
        assertEq(recipientB, address(vaultB));
        assertFalse(tripwire.armed());

        _deliver(0);
        _deliver(1);
        assertEq(token.balanceOf(address(vaultA)), 0);
        assertEq(token.balanceOf(address(vaultB)), 0);
        assertEq(token.balanceOf(cold), 1000e18);

        _react(_log(thief, THRESHOLD + 1));
        assertEq(system.callbackCount(), 2);

        _deliver(0);
        assertEq(token.balanceOf(cold), 1000e18);
    }

    function test_ignores() public {
        IReactive.LogRecord memory log_ = _log(thief, THRESHOLD - 1);
        _react(log_);

        tripwire.setAllowed(friend, true);
        _react(_log(friend, THRESHOLD));

        log_ = _log(thief, THRESHOLD);
        log_.data = "";
        _react(log_);

        log_ = _log(thief, THRESHOLD);
        log_.chainId = ORIGIN + 1;
        _react(log_);

        log_ = _log(thief, THRESHOLD);
        log_.data = abi.encode(THRESHOLD, uint256(0));
        _react(log_);

        log_ = _log(thief, THRESHOLD);
        log_.contractAddress = address(new MockToken());
        _react(log_);

        log_ = _log(thief, THRESHOLD);
        log_.topic1 = uint256(uint160(stranger));
        _react(log_);

        assertEq(system.callbackCount(), 0);
        assertTrue(tripwire.armed());

        _react(_log(thief, THRESHOLD));
        assertEq(system.callbackCount(), 2);
    }

    function test_sweepAuth() public {
        vm.expectPartialRevert(AbstractPayer.NotAuthorized.selector);
        vm.prank(stranger);
        vaultA.sweep(address(tripwire), 1);

        vm.expectPartialRevert(AbstractCallback.CallbackNotAuthorized.selector);
        vm.prank(proxy);
        vaultA.sweep(stranger, 1);

        vm.expectRevert("not owner");
        vm.prank(stranger);
        vaultA.withdraw(address(token), 1);

        IReactive.LogRecord memory log_ = _log(thief, THRESHOLD);
        vm.expectPartialRevert(AbstractPayer.NotAuthorized.selector);
        vm.prank(stranger);
        tripwire.react(log_);

        vm.startPrank(stranger);
        vm.expectRevert(Tripwire.NotOwner.selector);
        tripwire.watch(address(token), 1);
        vm.expectRevert(Tripwire.NotOwner.selector);
        tripwire.setAllowed(stranger, true);
        vm.expectRevert(Tripwire.NotOwner.selector);
        tripwire.addVault(1, stranger);
        vm.expectRevert(Tripwire.NotOwner.selector);
        tripwire.setArmed(false);
        vm.stopPrank();

        assertEq(token.balanceOf(address(vaultA)), 700e18);
    }
}
