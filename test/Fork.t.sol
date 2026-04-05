// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

interface IERC20Minimal {
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
}

interface IUniswapV2Router02 {
    function WETH() external pure returns (address);

    function swapExactETHForTokens(
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external payable returns (uint256[] memory amounts);
}

contract ForkTest is Test {
    address internal constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address internal constant UNISWAP_V2_ROUTER = 0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D;

    IERC20Minimal internal usdc = IERC20Minimal(USDC);
    IUniswapV2Router02 internal router = IUniswapV2Router02(UNISWAP_V2_ROUTER);

    address internal user = address(0xB0B);

    function setUp() public {
        vm.createSelectFork(vm.envString("MAINNET_RPC_URL"), 20_000_000);
    }

    function test_ReadUSDCTotalSupply() public view {
        uint256 supply = usdc.totalSupply();
        assertGt(supply, 0);
    }

    function test_UniswapV2SwapExactETHForUSDC() public {
        vm.deal(user, 1 ether);

        address[] memory path = new address[](2);
        path[0] = router.WETH();
        path[1] = USDC;

        uint256 beforeBalance = usdc.balanceOf(user);

        vm.prank(user);
        uint256[] memory amounts = router.swapExactETHForTokens{value: 0.1 ether}(
            1,
            path,
            user,
            block.timestamp + 1 hours
        );

        uint256 afterBalance = usdc.balanceOf(user);

        assertEq(amounts.length, 2);
        assertGt(amounts[1], 0);
        assertGt(afterBalance, beforeBalance);
    }

    function test_RollForkChangesBlockNumber() public {
        uint256 currentBlock = block.number;
        vm.rollFork(currentBlock + 10);
        assertEq(block.number, currentBlock + 10);
    }
}
