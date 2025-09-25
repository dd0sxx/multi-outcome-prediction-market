// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

error MarketAlreadyExists();
error MarketDoesNotExist();
error InvalidOutcomeCount();
error InvalidOutcomeIndex();
error InvalidOracle();
error OnlyOracle();
error OnlyManager();
error OutcomeAlreadyResolved();
error MarketAlreadyResolved();
error InsufficientBalanceReceived();
error InvalidCallbackSender();
error CallbackFailed(bytes reason);
error ZeroAmount();
error InvalidRecipient();
error WrongResultToken();
error AlreadyInitialized();
error Unresolved();
