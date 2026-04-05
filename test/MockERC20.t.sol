// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockERC20.sol";

contract MockERC20Test is Test {
    MockERC20 internal token;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);
    address internal charlie = address(0xCA11);

    function setUp() public {
        token = new MockERC20("Mock Token", "MCK");
    }

    function test_NameAndSymbolSetCorrectly() public {
        assertEq(token.name(), "Mock Token");
        assertEq(token.symbol(), "MCK");
        assertEq(token.decimals(), 18);
    }

    function test_MintIncreasesTotalSupply() public {
        token.mint(alice, 100 ether);
        assertEq(token.totalSupply(), 100 ether);
    }

    function test_MintIncreasesReceiverBalance() public {
        token.mint(alice, 250 ether);
        assertEq(token.balanceOf(alice), 250 ether);
    }

    function test_MintToZeroAddressReverts() public {
        vm.expectRevert(MockERC20.ZeroAddress.selector);
        token.mint(address(0), 100 ether);
    }

    function test_TransferWorks() public {
        token.mint(alice, 100 ether);

        vm.prank(alice);
        bool success = token.transfer(bob, 40 ether);

        assertTrue(success);
        assertEq(token.balanceOf(alice), 60 ether);
        assertEq(token.balanceOf(bob), 40 ether);
    }

    function test_TransferRevertsIfInsufficientBalance() public {
        token.mint(alice, 10 ether);

        vm.prank(alice);
        vm.expectRevert(MockERC20.InsufficientBalance.selector);
        token.transfer(bob, 11 ether);
    }

    function test_TransferToZeroAddressReverts() public {
        token.mint(alice, 50 ether);

        vm.prank(alice);
        vm.expectRevert(MockERC20.ZeroAddress.selector);
        token.transfer(address(0), 1 ether);
    }

    function test_ApproveSetsAllowance() public {
        vm.prank(alice);
        bool success = token.approve(bob, 75 ether);

        assertTrue(success);
        assertEq(token.allowance(alice, bob), 75 ether);
    }

    function test_ApproveToZeroAddressReverts() public {
        vm.prank(alice);
        vm.expectRevert(MockERC20.ZeroAddress.selector);
        token.approve(address(0), 10 ether);
    }

    function test_TransferFromWorks() public {
        token.mint(alice, 100 ether);

        vm.prank(alice);
        token.approve(bob, 30 ether);

        vm.prank(bob);
        bool success = token.transferFrom(alice, charlie, 30 ether);

        assertTrue(success);
        assertEq(token.balanceOf(alice), 70 ether);
        assertEq(token.balanceOf(charlie), 30 ether);
    }

    function test_TransferFromReducesAllowance() public {
        token.mint(alice, 100 ether);

        vm.prank(alice);
        token.approve(bob, 50 ether);

        vm.prank(bob);
        token.transferFrom(alice, charlie, 20 ether);

        assertEq(token.allowance(alice, bob), 30 ether);
    }

    function test_TransferFromRevertsWithoutEnoughAllowance() public {
        token.mint(alice, 100 ether);

        vm.prank(alice);
        token.approve(bob, 10 ether);

        vm.prank(bob);
        vm.expectRevert(MockERC20.InsufficientAllowance.selector);
        token.transferFrom(alice, charlie, 11 ether);
    }

    function test_TransferFromRevertsIfOwnerBalanceTooLow() public {
        token.mint(alice, 5 ether);

        vm.prank(alice);
        token.approve(bob, 10 ether);

        vm.prank(bob);
        vm.expectRevert(MockERC20.InsufficientBalance.selector);
        token.transferFrom(alice, charlie, 10 ether);
    }

    function test_TotalSupplyDoesNotChangeOnTransfer() public {
        token.mint(alice, 100 ether);
        uint256 supplyBefore = token.totalSupply();

        vm.prank(alice);
        token.transfer(bob, 25 ether);

        assertEq(token.totalSupply(), supplyBefore);
    }
}