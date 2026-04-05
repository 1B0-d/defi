// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./MockERC20.sol";

contract LendingPool {
    error NotOwner();
    error ZeroAmount();
    error NoCollateral();
    error ExceedsMaxLTV();
    error HealthFactorTooLow();
    error PositionHealthy();
    error InsufficientCollateral();
    error InsufficientDebt();
    error InsufficientLiquidity();
    error TransferFailed();
    error InvalidPrice();

    struct Position {
        uint256 deposited;
        uint256 borrowed;
        uint256 lastAccruedAt;
    }

    MockERC20 public immutable collateralToken;
    MockERC20 public immutable debtToken;
    address public immutable owner;

    mapping(address => Position) public positions;

    uint256 public totalDeposits;
    uint256 public totalBorrowed;

    uint256 public collateralPrice = 1e18; // 1 collateral = 1 debt initially
    uint256 public debtPrice = 1e18;

    uint256 public constant BPS = 10_000;
    uint256 public constant YEAR = 365 days;

    uint256 public constant MAX_LTV_BPS = 7_500;          // 75%
    uint256 public constant LIQUIDATION_BONUS_BPS = 500;  // 5%

    uint256 public constant BASE_RATE_BPS = 500;   // 5%
    uint256 public constant SLOPE_RATE_BPS = 1500; // + up to 15% linearly with utilization

    event Deposited(address indexed user, uint256 amount);
    event Borrowed(address indexed user, uint256 amount);
    event Repaid(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event Liquidated(address indexed liquidator, address indexed user, uint256 repaid, uint256 collateralSeized);
    event PriceUpdated(uint256 collateralPrice, uint256 debtPrice);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address _collateralToken, address _debtToken) {
        collateralToken = MockERC20(_collateralToken);
        debtToken = MockERC20(_debtToken);
        owner = msg.sender;
    }

    function setCollateralPrice(uint256 newPrice) external onlyOwner {
        if (newPrice == 0) revert InvalidPrice();
        collateralPrice = newPrice;
        emit PriceUpdated(collateralPrice, debtPrice);
    }

    function setDebtPrice(uint256 newPrice) external onlyOwner {
        if (newPrice == 0) revert InvalidPrice();
        debtPrice = newPrice;
        emit PriceUpdated(collateralPrice, debtPrice);
    }

    function currentBorrowRateBps() public view returns (uint256) {
        uint256 cash = debtToken.balanceOf(address(this));
        uint256 denominator = cash + totalBorrowed;

        if (denominator == 0) {
            return BASE_RATE_BPS;
        }

        uint256 utilization = (totalBorrowed * 1e18) / denominator;
        return BASE_RATE_BPS + ((utilization * SLOPE_RATE_BPS) / 1e18);
    }

    function deposit(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();

        _accrue(msg.sender);

        if (!collateralToken.transferFrom(msg.sender, address(this), amount)) revert TransferFailed();

        positions[msg.sender].deposited += amount;
        totalDeposits += amount;

        emit Deposited(msg.sender, amount);
    }

    function borrow(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();

        _accrue(msg.sender);

        Position storage p = positions[msg.sender];
        if (p.deposited == 0) revert NoCollateral();
        if (debtToken.balanceOf(address(this)) < amount) revert InsufficientLiquidity();

        p.borrowed += amount;
        totalBorrowed += amount;

        if (getLtvBps(msg.sender) > MAX_LTV_BPS) {
            p.borrowed -= amount;
            totalBorrowed -= amount;
            revert ExceedsMaxLTV();
        }

        if (!debtToken.transfer(msg.sender, amount)) revert TransferFailed();

        emit Borrowed(msg.sender, amount);
    }

    function repay(uint256 amount) external returns (uint256 repaid) {
        if (amount == 0) revert ZeroAmount();

        _accrue(msg.sender);

        Position storage p = positions[msg.sender];
        if (p.borrowed == 0) revert InsufficientDebt();

        repaid = amount > p.borrowed ? p.borrowed : amount;

        if (!debtToken.transferFrom(msg.sender, address(this), repaid)) revert TransferFailed();

        p.borrowed -= repaid;
        totalBorrowed -= repaid;

        emit Repaid(msg.sender, repaid);
    }

    function withdraw(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();

        _accrue(msg.sender);

        Position storage p = positions[msg.sender];
        if (p.deposited < amount) revert InsufficientCollateral();

        p.deposited -= amount;
        totalDeposits -= amount;

        if (p.borrowed > 0 && getHealthFactor(msg.sender) <= 1e18) {
            p.deposited += amount;
            totalDeposits += amount;
            revert HealthFactorTooLow();
        }

        if (!collateralToken.transfer(msg.sender, amount)) revert TransferFailed();

        emit Withdrawn(msg.sender, amount);
    }

    function liquidate(address user, uint256 repayAmount) external returns (uint256 collateralSeized) {
        if (repayAmount == 0) revert ZeroAmount();

        _accrue(user);

        if (getHealthFactor(user) >= 1e18) revert PositionHealthy();

        Position storage p = positions[user];
        if (p.borrowed == 0) revert InsufficientDebt();

        uint256 actualRepay = repayAmount > p.borrowed ? p.borrowed : repayAmount;

        if (!debtToken.transferFrom(msg.sender, address(this), actualRepay)) revert TransferFailed();

        uint256 repayValue = (actualRepay * debtPrice) / 1e18;
        collateralSeized = (((repayValue * (BPS + LIQUIDATION_BONUS_BPS)) / BPS) * 1e18) / collateralPrice;

        if (collateralSeized > p.deposited) {
            collateralSeized = p.deposited;
        }

        p.borrowed -= actualRepay;
        totalBorrowed -= actualRepay;

        p.deposited -= collateralSeized;
        totalDeposits -= collateralSeized;

        if (!collateralToken.transfer(msg.sender, collateralSeized)) revert TransferFailed();

        emit Liquidated(msg.sender, user, actualRepay, collateralSeized);
    }

    function accrueInterest(address user) external {
        _accrue(user);
    }

    function getBorrowBalance(address user) public view returns (uint256) {
        Position memory p = positions[user];

        if (p.borrowed == 0) return 0;
        if (p.lastAccruedAt == 0) return p.borrowed;

        uint256 elapsed = block.timestamp - p.lastAccruedAt;
        if (elapsed == 0) return p.borrowed;

        uint256 rateBps = currentBorrowRateBps();
        uint256 interest = (p.borrowed * rateBps * elapsed) / (BPS * YEAR);

        return p.borrowed + interest;
    }

    function getHealthFactor(address user) public view returns (uint256) {
        uint256 debt = getBorrowBalance(user);
        if (debt == 0) return type(uint256).max;

        uint256 collateralValue = (positions[user].deposited * collateralPrice) / 1e18;
        uint256 debtValue = (debt * debtPrice) / 1e18;

        return (((collateralValue * MAX_LTV_BPS) / BPS) * 1e18) / debtValue;
    }

    function getLtvBps(address user) public view returns (uint256) {
        uint256 debt = getBorrowBalance(user);
        if (debt == 0) return 0;

        uint256 collateralValue = (positions[user].deposited * collateralPrice) / 1e18;
        if (collateralValue == 0) return type(uint256).max;

        uint256 debtValue = (debt * debtPrice) / 1e18;
        return (debtValue * BPS) / collateralValue;
    }

    function getPosition(address user) external view returns (uint256 deposited, uint256 borrowed, uint256 healthFactor) {
        deposited = positions[user].deposited;
        borrowed = getBorrowBalance(user);
        healthFactor = getHealthFactor(user);
    }

    function _accrue(address user) internal {
        Position storage p = positions[user];

        if (p.lastAccruedAt == 0) {
            p.lastAccruedAt = block.timestamp;
            return;
        }

        if (p.borrowed == 0) {
            p.lastAccruedAt = block.timestamp;
            return;
        }

        uint256 elapsed = block.timestamp - p.lastAccruedAt;
        if (elapsed == 0) return;

        uint256 rateBps = currentBorrowRateBps();
        uint256 interest = (p.borrowed * rateBps * elapsed) / (BPS * YEAR);

        if (interest > 0) {
            p.borrowed += interest;
            totalBorrowed += interest;
        }

        p.lastAccruedAt = block.timestamp;
    }
}