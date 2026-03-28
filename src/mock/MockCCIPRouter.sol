// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ICCIPRouter, ICCIPReceiver, CCIPTypes} from "../bridge/ICCIPRouter.sol";

/// @title MockCCIPRouter
/// @notice Simulates Chainlink CCIP Router for local testing.
///         Stores pending messages and allows manual delivery to receivers.
contract MockCCIPRouter is ICCIPRouter {
    using SafeERC20 for IERC20;

    uint256 public constant MOCK_FEE = 0.01 ether;
    uint256 private s_nonce;

    struct PendingMessage {
        uint64 destChainSelector;
        address receiver;
        bytes data;
        CCIPTypes.TokenAmount[] tokenAmounts;
        address sender;
        bool delivered;
    }

    PendingMessage[] public s_pendingMessages;

    event MessageSent(bytes32 indexed messageId, uint64 destChainSelector, address receiver);
    event MessageDelivered(bytes32 indexed messageId, address receiver);

    function ccipSend(uint64 destinationChainSelector, CCIPTypes.EVM2AnyMessage calldata message)
        external
        payable
        override
        returns (bytes32 messageId)
    {
        address receiver = abi.decode(message.receiver, (address));
        messageId = keccak256(abi.encodePacked(block.timestamp, s_nonce++));

        // Pull tokens from sender
        PendingMessage storage pm = s_pendingMessages.push();
        pm.destChainSelector = destinationChainSelector;
        pm.receiver = receiver;
        pm.data = message.data;
        pm.sender = msg.sender;
        pm.delivered = false;

        for (uint256 i; i < message.tokenAmounts.length; i++) {
            IERC20(message.tokenAmounts[i].token).safeTransferFrom(
                msg.sender, address(this), message.tokenAmounts[i].amount
            );
            pm.tokenAmounts.push(message.tokenAmounts[i]);
        }

        emit MessageSent(messageId, destinationChainSelector, receiver);
    }

    function getFee(uint64, CCIPTypes.EVM2AnyMessage calldata) external pure override returns (uint256) {
        return MOCK_FEE;
    }

    /// @notice Manually deliver a pending message to its receiver (simulates cross-chain delivery).
    function deliverMessage(uint256 index, uint64 sourceChainSelector) external {
        PendingMessage storage pm = s_pendingMessages[index];
        require(!pm.delivered, "Already delivered");
        pm.delivered = true;

        // Build the Any2EVMMessage
        CCIPTypes.Any2EVMMessage memory msg_ = CCIPTypes.Any2EVMMessage({
            messageId: keccak256(abi.encodePacked("deliver", index)),
            sourceChainSelector: sourceChainSelector,
            sender: abi.encode(pm.sender),
            data: pm.data,
            tokenAmounts: pm.tokenAmounts
        });

        // Transfer tokens to receiver
        for (uint256 i; i < pm.tokenAmounts.length; i++) {
            IERC20(pm.tokenAmounts[i].token).safeTransfer(pm.receiver, pm.tokenAmounts[i].amount);
        }

        // Call receiver
        ICCIPReceiver(pm.receiver).ccipReceive(msg_);

        emit MessageDelivered(keccak256(abi.encodePacked("deliver", index)), pm.receiver);
    }

    function pendingCount() external view returns (uint256) {
        return s_pendingMessages.length;
    }
}
