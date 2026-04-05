// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockERC20.sol";
import "../src/LendingPool.sol";

contract LendingPoolTest is Test {
    MockERC20 internal collateral;
    MockERC20 internal debt;
    LendingPool internal pool;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);
    address internal liquidator = address(0xCA11);

    function setUp() public {
        collateral = new MockERC20("Collateral", "COL");
        debt = new MockERC20("Debt", "DEBT");
        pool = new LendingPool(address(collateral), address(debt));

        collateral.mint(alice, 10_000 ether);
        collateral.mint(bob, 10_000 ether);
        collateral.mint(liquidator, 10_000 ether);

        debt.mint(alice, 10_000 ether);
        debt.mint(bob, 10_000 ether);
        debt.mint(liquidator, 10_000 ether);

        debt.mint(address(pool), 1_000_000 ether);

        vm.startPrank(alice);
        collateral.approve(address(pool), type(uint256).max);
        debt.approve(address(pool), type(uint256).max);
        vm.stopPrank();

        vm.startPrank(bob);
        collateral.approve(address(pool), type(uint256).max);
        debt.approve(address(pool), type(uint256).max);
        vm.stopPrank();

        vm.startPrank(liquidator);
        collateral.approve(address(pool), type(uint256).max);
        debt.approve(address(pool), type(uint256).max);
        vm.stopPrank();
    }

    function test_DepositWorks() public {
        vm.prank(alice);
        pool.deposit(1000 ether);

        (uint256 deposited,,) = pool.positions(alice);
        assertEq(deposited, 1000 ether);
        assertEq(collateral.balanceOf(address(pool)), 1000 ether);
    }

    function test_WithdrawWithoutDebtWorks() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.withdraw(400 ether);
        vm.stopPrank();

        (uint256 deposited,,) = pool.positions(alice);
        assertEq(deposited, 600 ether);
    }

    function test_BorrowWithinLimitWorks() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.borrow(700 ether);
        vm.stopPrank();

        (,uint256 borrowed,) = pool.positions(alice);
        assertEq(borrowed, 700 ether);
        assertEq(debt.balanceOf(alice), 10_700 ether);
    }

    function test_BorrowExceedingLTVReverts() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        vm.expectRevert(LendingPool.ExceedsMaxLTV.selector);
        pool.borrow(800 ether);
        vm.stopPrank();
    }

    function test_PartialRepayWorks() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.borrow(600 ether);
        pool.repay(200 ether);
        vm.stopPrank();

        (,uint256 borrowed,) = pool.positions(alice);
        assertEq(borrowed, 400 ether);
    }

    function test_FullRepayWorks() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.borrow(600 ether);
        pool.repay(type(uint256).max);
        vm.stopPrank();

        (,uint256 borrowed,) = pool.positions(alice);
        assertEq(borrowed, 0);
    }

    function test_BorrowWithZeroCollateralReverts() public {
        vm.prank(alice);
        vm.expectRevert(LendingPool.NoCollateral.selector);
        pool.borrow(100 ether);
    }

    function test_WithdrawUnsafePositionReverts() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.borrow(700 ether);

        vm.expectRevert(LendingPool.HealthFactorTooLow.selector);
        pool.withdraw(100 ether);
        vm.stopPrank();
    }

    function test_LiquidationAfterPriceDropWorks() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.borrow(700 ether);
        vm.stopPrank();

        pool.setCollateralPrice(0.8 ether);

        uint256 beforeCollateral = collateral.balanceOf(liquidator);

        vm.prank(liquidator);
        uint256 seized = pool.liquidate(alice, 200 ether);

        assertGt(seized, 0);
        assertGt(collateral.balanceOf(liquidator), beforeCollateral);

        (uint256 deposited, uint256 borrowed,) = pool.positions(alice);
        assertLt(deposited, 1000 ether);
        assertLt(borrowed, 700 ether);
    }

    function test_InterestAccruesOverTime() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.borrow(500 ether);
        vm.stopPrank();

        uint256 beforeDebt = pool.getBorrowBalance(alice);

        vm.warp(block.timestamp + 365 days);

        uint256 afterDebt = pool.getBorrowBalance(alice);
        assertGt(afterDebt, beforeDebt);

        pool.accrueInterest(alice);
        (,uint256 storedBorrowed,) = pool.positions(alice);
        assertGt(storedBorrowed, 500 ether);
    }

    function test_HealthFactorDropsAfterPriceDrop() public {
        vm.startPrank(alice);
        pool.deposit(1000 ether);
        pool.borrow(700 ether);
        vm.stopPrank();

        uint256 beforeHF = pool.getHealthFactor(alice);
        pool.setCollateralPrice(0.8 ether);
        uint256 afterHF = pool.getHealthFactor(alice);

        assertLt(afterHF, beforeHF);
        assertLt(afterHF, 1e18);
    }

    function test_RepayZeroReverts() public {
        vm.prank(alice);
        vm.expectRevert(LendingPool.ZeroAmount.selector);
        pool.repay(0);
    }
}