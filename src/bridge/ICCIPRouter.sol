// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Minimal CCIP types used across the bridge contracts.
library CCIPTypes {
    struct EVM2AnyMessage {
        bytes receiver;             // abi-encoded destination address
        bytes data;                 // payload
        TokenAmount[] tokenAmounts; // tokens to transfer
        bytes extraArgs;            // unused in mock
        address feeToken;           // address(0) = pay in native
    }

    struct Any2EVMMessage {
        bytes32 messageId;
        uint64 sourceChainSelector;
        bytes sender;               // abi-encoded sender on source chain
        bytes data;                 // payload
        TokenAmount[] tokenAmounts;
    }

    struct TokenAmount {
        address token;
        uint256 amount;
    }
}

/// @notice Interface for the CCIP Router (send side).
interface ICCIPRouter {
    function ccipSend(uint64 destinationChainSelector, CCIPTypes.EVM2AnyMessage calldata message)
        external
        payable
        returns (bytes32 messageId);

    function getFee(uint64 destinationChainSelector, CCIPTypes.EVM2AnyMessage calldata message)
        external
        view
        returns (uint256 fee);
}

/// @notice Interface that CCIP message receivers must implement.
interface ICCIPReceiver {
    function ccipReceive(CCIPTypes.Any2EVMMessage calldata message) external;
}
