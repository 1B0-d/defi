// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "forge-std/StdInvariant.sol";
import "../src/MockERC20.sol";

contract ERC20Handler is Test {
    MockERC20 public token;

    address[] public actors;

    constructor(MockERC20 _token) {
        token = _token;

        actors.push(address(0xA11CE));
        actors.push(address(0xB0B));
        actors.push(address(0xCA11));
        actors.push(address(0xD0D0));

        token.mint(actors[0], 1_000_000 ether);
    }

    function transfer(uint256 fromSeed, uint256 toSeed, uint256 amount) public {
        address from = actors[fromSeed % actors.length];
        address to = actors[toSeed % actors.length];

        if (from == to) return;

        uint256 balance = token.balanceOf(from);
        if (balance == 0) return;

        amount = bound(amount, 0, balance);

        vm.prank(from);
        token.transfer(to, amount);
    }

    function approve(uint256 ownerSeed, uint256 spenderSeed, uint256 amount) public {
        address owner = actors[ownerSeed % actors.length];
        address spender = actors[spenderSeed % actors.length];

        if (owner == spender) return;

        vm.prank(owner);
        token.approve(spender, amount);
    }

    function transferFrom(uint256 spenderSeed, uint256 fromSeed, uint256 toSeed, uint256 amount) public {
        address spender = actors[spenderSeed % actors.length];
        address from = actors[fromSeed % actors.length];
        address to = actors[toSeed % actors.length];

        if (from == to || spender == address(0) || from == address(0) || to == address(0)) return;

        uint256 allowed = token.allowance(from, spender);
        uint256 balance = token.balanceOf(from);

        uint256 maxAmount = allowed < balance ? allowed : balance;
        if (maxAmount == 0) return;

        amount = bound(amount, 0, maxAmount);

        vm.prank(spender);
        token.transferFrom(from, to, amount);
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function getActor(uint256 index) external view returns (address) {
        return actors[index];
    }
}

contract MockERC20InvariantTest is StdInvariant, Test {
    MockERC20 internal token;
    ERC20Handler internal handler;

    function setUp() public {
        token = new MockERC20("Mock Token", "MCK");
        handler = new ERC20Handler(token);

        targetContract(address(handler));
    }

    function invariant_TotalSupplyNeverChangesAfterTransfers() public view {
        assertEq(token.totalSupply(), 1_000_000 ether);
    }

    function invariant_NoAddressBalanceExceedsTotalSupply() public view {
        uint256 count = handler.actorCount();
        uint256 supply = token.totalSupply();

        for (uint256 i = 0; i < count; i++) {
            address actor = handler.getActor(i);
            assertLe(token.balanceOf(actor), supply);
        }
    }

    function invariant_SumOfKnownActorBalancesEqualsTotalSupply() public view {
        uint256 count = handler.actorCount();
        uint256 sum;

        for (uint256 i = 0; i < count; i++) {
            sum += token.balanceOf(handler.getActor(i));
        }

        assertEq(sum, token.totalSupply());
    }
}