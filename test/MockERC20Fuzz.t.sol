// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockERC20.sol";

contract MockERC20FuzzTest is Test {
    MockERC20 internal token;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    function setUp() public {
        token = new MockERC20("Mock Token", "MCK");
    }

    function testFuzz_TransferWorksWhenAmountWithinBalance(uint256 minted, uint256 amount) public {
        minted = bound(minted, 1, type(uint128).max);
        amount = bound(amount, 0, minted);

        token.mint(alice, minted);

        vm.prank(alice);
        bool success = token.transfer(bob, amount);

        assertTrue(success);
        assertEq(token.balanceOf(alice), minted - amount);
        assertEq(token.balanceOf(bob), amount);
        assertEq(token.totalSupply(), minted);
    }

    function testFuzz_TransferRevertsWhenAmountExceedsBalance(uint256 minted, uint256 extra) public {
        minted = bound(minted, 0, type(uint128).max - 1);
        extra = bound(extra, 1, type(uint128).max);

        token.mint(alice, minted);

        vm.prank(alice);
        vm.expectRevert(MockERC20.InsufficientBalance.selector);
        token.transfer(bob, minted + extra);
    }

    function testFuzz_ApproveAndTransferFrom(uint256 minted, uint256 approved, uint256 amount) public {
        minted = bound(minted, 1, type(uint128).max);
        approved = bound(approved, 0, minted);
        amount = bound(amount, 0, approved);

        token.mint(alice, minted);

        vm.prank(alice);
        token.approve(bob, approved);

        vm.prank(bob);
        bool success = token.transferFrom(alice, bob, amount);

        assertTrue(success);
        assertEq(token.balanceOf(alice), minted - amount);
        assertEq(token.balanceOf(bob), amount);
        assertEq(token.allowance(alice, bob), approved - amount);
        assertEq(token.totalSupply(), minted);
    }
}