// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ICCIPRouter, ICCIPReceiver, CCIPTypes} from "./ICCIPRouter.sol";

/// @title CCIPLiquidityRelay
/// @notice Bridges liquidity requests between the Spoke (L2) and Hub (L1) via CCIP.
///         On the Spoke side: sends LiquidityRequest to Hub, receives USDC back.
///         On the Hub side: receives requests, sends USDC to Spoke.
contract CCIPLiquidityRelay is ICCIPReceiver, Ownable {
    using SafeERC20 for IERC20;

    ICCIPRouter public immutable i_ccipRouter;
    IERC20 public immutable i_usdc;

    // Chain selectors
    uint64 public s_hubChainSelector;
    uint64 public s_spokeChainSelector;

    // Authorized counterparts
    address public s_hubRelay;   // address of the relay on the Hub chain
    address public s_spokeRelay; // address of the relay on the Spoke chain (self if we're the spoke)

    // Authorized spoke contract that can request liquidity
    address public s_usdcRouter;

    // Pending liquidity requests (spoke-side tracking)
    struct LiquidityRequest {
        uint256 amount;
        address borrower;
        uint64 spokeChainId;
        bool fulfilled;
    }

    mapping(bytes32 requestId => LiquidityRequest) public requests;
    uint256 private s_requestNonce;

    // ── Events ──

    event LiquidityRequested(bytes32 indexed requestId, uint256 amount, address borrower);
    event LiquidityFulfilled(bytes32 indexed requestId, uint256 amount, address borrower);
    event LiquidityReceived(uint256 amount, address borrower);
    event HubTopUpSent(bytes32 indexed requestId, uint256 amount);

    // ── Errors ──

    error CCIPLiquidityRelay__OnlyRouter();
    error CCIPLiquidityRelay__OnlyUSDCRouter();
    error CCIPLiquidityRelay__UnauthorizedSender();
    error CCIPLiquidityRelay__RequestAlreadyFulfilled();
    error CCIPLiquidityRelay__InsufficientBalance();

    modifier onlyCCIPRouter() {
        if (msg.sender != address(i_ccipRouter)) revert CCIPLiquidityRelay__OnlyRouter();
        _;
    }

    modifier onlyUSDCRouter() {
        if (msg.sender != s_usdcRouter) revert CCIPLiquidityRelay__OnlyUSDCRouter();
        _;
    }

    constructor(address _ccipRouter, address _usdc) Ownable(msg.sender) {
        i_ccipRouter = ICCIPRouter(_ccipRouter);
        i_usdc = IERC20(_usdc);
    }

    // ── Admin ──

    function setHubChainSelector(uint64 _selector) external onlyOwner {
        s_hubChainSelector = _selector;
    }

    function setSpokeChainSelector(uint64 _selector) external onlyOwner {
        s_spokeChainSelector = _selector;
    }

    function setHubRelay(address _hubRelay) external onlyOwner {
        s_hubRelay = _hubRelay;
    }

    function setSpokeRelay(address _spokeRelay) external onlyOwner {
        s_spokeRelay = _spokeRelay;
    }

    function setUSDCRouter(address _usdcRouter) external onlyOwner {
        s_usdcRouter = _usdcRouter;
    }

    // ══════════════════════════════════════════
    // Spoke-side: Request liquidity from Hub
    // ══════════════════════════════════════════

    /// @notice Send a liquidity request to the Hub via CCIP.
    /// @return requestId Unique identifier for tracking this request.
    function requestLiquidity(uint256 amount, address borrower)
        external
        onlyUSDCRouter
        returns (bytes32 requestId)
    {
        requestId = keccak256(abi.encodePacked(block.timestamp, s_requestNonce++, borrower, amount));

        requests[requestId] = LiquidityRequest({
            amount: amount,
            borrower: borrower,
            spokeChainId: s_spokeChainSelector,
            fulfilled: false
        });

        // Encode the request payload
        bytes memory payload = abi.encode(requestId, amount, borrower, s_spokeChainSelector);

        // Build CCIP message (no tokens sent with request, just data)
        CCIPTypes.TokenAmount[] memory tokenAmounts = new CCIPTypes.TokenAmount[](0);
        CCIPTypes.EVM2AnyMessage memory message = CCIPTypes.EVM2AnyMessage({
            receiver: abi.encode(s_hubRelay),
            data: payload,
            tokenAmounts: tokenAmounts,
            extraArgs: "",
            feeToken: address(0)
        });

        uint256 fee = i_ccipRouter.getFee(s_hubChainSelector, message);
        i_ccipRouter.ccipSend{value: fee}(s_hubChainSelector, message);

        emit LiquidityRequested(requestId, amount, borrower);
    }

    // ══════════════════════════════════════════
    // Hub-side: Receive request and send USDC back
    // ══════════════════════════════════════════

    /// @notice CCIP callback. On the Hub: receives a liquidity request and sends USDC.
    ///         On the Spoke: receives the USDC fulfillment.
    function ccipReceive(CCIPTypes.Any2EVMMessage calldata message) external override onlyCCIPRouter {
        address sender = abi.decode(message.sender, (address));

        // Check if this is a fulfillment (has tokens) or a request (no tokens)
        if (message.tokenAmounts.length > 0) {
            // This is a fulfillment arriving on the Spoke side
            _handleFulfillment(message);
        } else {
            // This is a request arriving on the Hub side
            if (sender != s_spokeRelay) revert CCIPLiquidityRelay__UnauthorizedSender();
            _handleRequest(message);
        }
    }

    function _handleRequest(CCIPTypes.Any2EVMMessage calldata message) internal {
        (bytes32 requestId, uint256 amount, address borrower, uint64 spokeChainId) =
            abi.decode(message.data, (bytes32, uint256, address, uint64));

        // Check Hub has enough USDC
        uint256 balance = i_usdc.balanceOf(address(this));
        if (balance < amount) revert CCIPLiquidityRelay__InsufficientBalance();

        // Send USDC back to Spoke via CCIP
        i_usdc.approve(address(i_ccipRouter), amount);

        CCIPTypes.TokenAmount[] memory tokenAmounts = new CCIPTypes.TokenAmount[](1);
        tokenAmounts[0] = CCIPTypes.TokenAmount({token: address(i_usdc), amount: amount});

        // Encode fulfillment data
        bytes memory payload = abi.encode(requestId, amount, borrower);

        CCIPTypes.EVM2AnyMessage memory response = CCIPTypes.EVM2AnyMessage({
            receiver: abi.encode(s_spokeRelay),
            data: payload,
            tokenAmounts: tokenAmounts,
            extraArgs: "",
            feeToken: address(0)
        });

        uint256 fee = i_ccipRouter.getFee(spokeChainId, response);
        i_ccipRouter.ccipSend{value: fee}(spokeChainId, response);

        emit HubTopUpSent(requestId, amount);
    }

    function _handleFulfillment(CCIPTypes.Any2EVMMessage calldata message) internal {
        (bytes32 requestId, uint256 amount, address borrower) =
            abi.decode(message.data, (bytes32, uint256, address));

        LiquidityRequest storage req = requests[requestId];
        if (req.fulfilled) revert CCIPLiquidityRelay__RequestAlreadyFulfilled();
        req.fulfilled = true;

        // Transfer USDC to the USDCRouter (which will release to borrower)
        i_usdc.safeTransfer(s_usdcRouter, amount);

        emit LiquidityFulfilled(requestId, amount, borrower);
    }

    /// @notice Fund this relay with USDC (Hub-side: protocol deposits liquidity).
    function fundRelay(uint256 amount) external {
        i_usdc.safeTransferFrom(msg.sender, address(this), amount);
    }

    receive() external payable {}
}
