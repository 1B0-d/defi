// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockERC20.sol";
import "../src/AMM.sol";
import "../src/LPToken.sol";

contract AMMTest is Test {
    MockERC20 internal tokenA;
    MockERC20 internal tokenB;
    AMM internal amm;
    LPToken internal lpToken;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    function setUp() public {
        tokenA = new MockERC20("Token A", "TKA");
        tokenB = new MockERC20("Token B", "TKB");
        amm = new AMM(address(tokenA), address(tokenB));
        lpToken = amm.lpToken();

        tokenA.mint(alice, 1_000_000 ether);
        tokenB.mint(alice, 1_000_000 ether);
        tokenA.mint(bob, 1_000_000 ether);
        tokenB.mint(bob, 1_000_000 ether);

        vm.startPrank(alice);
        tokenA.approve(address(amm), type(uint256).max);
        tokenB.approve(address(amm), type(uint256).max);
        vm.stopPrank();

        vm.startPrank(bob);
        tokenA.approve(address(amm), type(uint256).max);
        tokenB.approve(address(amm), type(uint256).max);
        vm.stopPrank();
    }

    function test_AddLiquidity_FirstProvider() public {
        vm.prank(alice);
        uint256 lpMinted = amm.addLiquidity(1000 ether, 1000 ether);

        assertGt(lpMinted, 0);
        assertEq(amm.reserveA(), 1000 ether);
        assertEq(amm.reserveB(), 1000 ether);
        assertEq(lpToken.balanceOf(alice), lpMinted);
    }

    function test_AddLiquidity_SecondProvider() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        vm.prank(bob);
        uint256 lpMinted = amm.addLiquidity(500 ether, 500 ether);

        assertGt(lpMinted, 0);
        assertEq(amm.reserveA(), 1500 ether);
        assertEq(amm.reserveB(), 1500 ether);
    }

    function test_AddLiquidity_RevertOnWrongRatio() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        vm.prank(bob);
        vm.expectRevert(AMM.InvalidRatio.selector);
        amm.addLiquidity(500 ether, 400 ether);
    }

    function test_AddLiquidity_RevertOnZeroAmounts() public {
        vm.prank(alice);
        vm.expectRevert(AMM.ZeroAmount.selector);
        amm.addLiquidity(0, 100 ether);
    }

    function test_RemoveLiquidity_Partial() public {
        vm.startPrank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        uint256 aliceLP = lpToken.balanceOf(alice);
        uint256 beforeA = tokenA.balanceOf(alice);
        uint256 beforeB = tokenB.balanceOf(alice);

        amm.removeLiquidity(aliceLP / 2);

        assertGt(tokenA.balanceOf(alice), beforeA);
        assertGt(tokenB.balanceOf(alice), beforeB);
        vm.stopPrank();
    }

    function test_RemoveLiquidity_Full() public {
        vm.startPrank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        uint256 aliceLP = lpToken.balanceOf(alice);
        amm.removeLiquidity(aliceLP);

        assertEq(lpToken.balanceOf(alice), 0);
        vm.stopPrank();
    }

    function test_RemoveLiquidity_RevertOnZero() public {
        vm.prank(alice);
        vm.expectRevert(AMM.ZeroAmount.selector);
        amm.removeLiquidity(0);
    }

    function test_Swap_A_To_B() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        uint256 before = tokenB.balanceOf(bob);

        vm.prank(bob);
        uint256 out = amm.swap(address(tokenA), 100 ether, 1);

        assertGt(out, 0);
        assertGt(tokenB.balanceOf(bob), before);
    }

    function test_Swap_B_To_A() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        uint256 before = tokenA.balanceOf(bob);

        vm.prank(bob);
        uint256 out = amm.swap(address(tokenB), 100 ether, 1);

        assertGt(out, 0);
        assertGt(tokenA.balanceOf(bob), before);
    }

    function test_Swap_RevertOnZeroAmount() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        vm.prank(bob);
        vm.expectRevert(AMM.ZeroAmount.selector);
        amm.swap(address(tokenA), 0, 1);
    }

    function test_Swap_RevertOnBadToken() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        vm.prank(bob);
        vm.expectRevert(AMM.InvalidToken.selector);
        amm.swap(address(0x1234), 100 ether, 1);
    }

    function test_SlippageProtection() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        vm.prank(bob);
        vm.expectRevert(AMM.SlippageExceeded.selector);
        amm.swap(address(tokenA), 100 ether, 1000 ether);
    }

    function test_GetAmountOut_ReturnsPositiveValue() public view {
        uint256 out = amm.getAmountOut(100 ether, 1000 ether, 1000 ether);
        assertGt(out, 0);
    }

    function test_K_IncreasesOrStaysAfterSwap() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        uint256 kBefore = amm.reserveA() * amm.reserveB();

        vm.prank(bob);
        amm.swap(address(tokenA), 100 ether, 1);

        uint256 kAfter = amm.reserveA() * amm.reserveB();
        assertGe(kAfter, kBefore);
    }

    function test_LargeSwapHighPriceImpact() public {
        vm.prank(alice);
        amm.addLiquidity(1000 ether, 1000 ether);

        uint256 outSmall = amm.getAmountOut(10 ether, 1000 ether, 1000 ether);
        uint256 outLarge = amm.getAmountOut(500 ether, 1000 ether, 1000 ether);

        assertLt(outLarge / 500, outSmall / 10);
    }
}