// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./MockERC20.sol";
import "./LPToken.sol";

contract AMM {
    error InvalidToken();
    error SameToken();
    error ZeroAmount();
    error ZeroLiquidity();
    error InvalidRatio();
    error InsufficientLiquidity();
    error SlippageExceeded();
    error TransferFailed();

    MockERC20 public immutable tokenA;
    MockERC20 public immutable tokenB;
    LPToken public immutable lpToken;

    uint256 public reserveA;
    uint256 public reserveB;

    uint256 public constant FEE_NUMERATOR = 997;
    uint256 public constant FEE_DENOMINATOR = 1000;
    uint256 private constant MINIMUM_LIQUIDITY = 1000;

    event LiquidityAdded(
        address indexed provider,
        uint256 amountA,
        uint256 amountB,
        uint256 lpMinted
    );

    event LiquidityRemoved(
        address indexed provider,
        uint256 amountA,
        uint256 amountB,
        uint256 lpBurned
    );

    event Swap(
        address indexed user,
        address indexed tokenIn,
        uint256 amountIn,
        address indexed tokenOut,
        uint256 amountOut
    );

    constructor(address _tokenA, address _tokenB) {
        if (_tokenA == address(0) || _tokenB == address(0)) revert InvalidToken();
        if (_tokenA == _tokenB) revert SameToken();

        tokenA = MockERC20(_tokenA);
        tokenB = MockERC20(_tokenB);
        lpToken = new LPToken();
    }

    function addLiquidity(
        uint256 amountAIn,
        uint256 amountBIn
    ) external returns (uint256 lpMinted) {
        if (amountAIn == 0 || amountBIn == 0) revert ZeroAmount();

        if (!tokenA.transferFrom(msg.sender, address(this), amountAIn)) revert TransferFailed();
        if (!tokenB.transferFrom(msg.sender, address(this), amountBIn)) revert TransferFailed();

        uint256 _totalSupply = lpToken.totalSupply();

        if (_totalSupply == 0) {
            uint256 rootK = _sqrt(amountAIn * amountBIn);
            if (rootK <= MINIMUM_LIQUIDITY) revert ZeroLiquidity();

            lpMinted = rootK - MINIMUM_LIQUIDITY;
            lpToken.mint(address(0xdead), MINIMUM_LIQUIDITY);
        } else {
            if (reserveA * amountBIn != reserveB * amountAIn) revert InvalidRatio();

            uint256 lpFromA = (amountAIn * _totalSupply) / reserveA;
            uint256 lpFromB = (amountBIn * _totalSupply) / reserveB;
            lpMinted = _min(lpFromA, lpFromB);

            if (lpMinted == 0) revert ZeroLiquidity();
        }

        lpToken.mint(msg.sender, lpMinted);

        reserveA += amountAIn;
        reserveB += amountBIn;

        emit LiquidityAdded(msg.sender, amountAIn, amountBIn, lpMinted);
    }

    function removeLiquidity(
        uint256 lpAmount
    ) external returns (uint256 amountAOut, uint256 amountBOut) {
        if (lpAmount == 0) revert ZeroAmount();

        uint256 _totalSupply = lpToken.totalSupply();
        if (_totalSupply == 0) revert ZeroLiquidity();

        amountAOut = (lpAmount * reserveA) / _totalSupply;
        amountBOut = (lpAmount * reserveB) / _totalSupply;

        if (amountAOut == 0 || amountBOut == 0) revert InsufficientLiquidity();

        lpToken.burn(msg.sender, lpAmount);

        reserveA -= amountAOut;
        reserveB -= amountBOut;

        if (!tokenA.transfer(msg.sender, amountAOut)) revert TransferFailed();
        if (!tokenB.transfer(msg.sender, amountBOut)) revert TransferFailed();

        emit LiquidityRemoved(msg.sender, amountAOut, amountBOut, lpAmount);
    }

    function swap(
        address tokenIn,
        uint256 amountIn,
        uint256 minAmountOut
    ) external returns (uint256 amountOut) {
        if (amountIn == 0) revert ZeroAmount();

        bool isAToB = tokenIn == address(tokenA);
        bool isBToA = tokenIn == address(tokenB);
        if (!isAToB && !isBToA) revert InvalidToken();

        MockERC20 inToken = isAToB ? tokenA : tokenB;
        MockERC20 outToken = isAToB ? tokenB : tokenA;

        uint256 reserveIn = isAToB ? reserveA : reserveB;
        uint256 reserveOut = isAToB ? reserveB : reserveA;

        amountOut = getAmountOut(amountIn, reserveIn, reserveOut);
        if (amountOut < minAmountOut) revert SlippageExceeded();

        if (!inToken.transferFrom(msg.sender, address(this), amountIn)) revert TransferFailed();
        if (!outToken.transfer(msg.sender, amountOut)) revert TransferFailed();

        if (isAToB) {
            reserveA += amountIn;
            reserveB -= amountOut;
        } else {
            reserveB += amountIn;
            reserveA -= amountOut;
        }

        emit Swap(msg.sender, address(inToken), amountIn, address(outToken), amountOut);
    }

    function getAmountOut(
        uint256 amountIn,
        uint256 reserveIn,
        uint256 reserveOut
    ) public pure returns (uint256 amountOut) {
        if (amountIn == 0) revert ZeroAmount();
        if (reserveIn == 0 || reserveOut == 0) revert ZeroLiquidity();

        uint256 amountInWithFee = amountIn * FEE_NUMERATOR;
        uint256 numerator = amountInWithFee * reserveOut;
        uint256 denominator = (reserveIn * FEE_DENOMINATOR) + amountInWithFee;

        amountOut = numerator / denominator;
    }

    function getK() external view returns (uint256) {
        return reserveA * reserveB;
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function _sqrt(uint256 y) internal pure returns (uint256 z) {
        if (y > 3) {
            z = y;
            uint256 x = y / 2 + 1;
            while (x < z) {
                z = x;
                x = (y / x + x) / 2;
            }
        } else if (y != 0) {
            z = 1;
        }
    }
}