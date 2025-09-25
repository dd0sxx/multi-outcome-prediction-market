// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "forge-std/Script.sol";
import "../src/MultiOutcomeMarketManager.sol";
import "../src/MultiOutcomeMarketRouter.sol";
import "../src/mocks/MockUSDC.sol";

/// @title Deploy
/// @notice Deployment script for Multi-Outcome Positions Token system
/// @dev Run with: forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
contract Deploy is Script {
  // Configuration - adjust for different networks
  bool public constant DEPLOY_MOCK_USDC = true; // Set to false for mainnet/testnet with real USDC
  address public constant REAL_USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // Ethereum mainnet USDC address
    // (adjust for network)

  address public collateralToken;
  address public manager;
  address public router;

  function run() external {
    uint256 deployerPrivateKey;
    address deployer;

    // Try to get private key from environment, use test key if not found
    try vm.envUint("PRIVATE_KEY") returns (uint256 key) {
      deployerPrivateKey = key;
      deployer = vm.addr(deployerPrivateKey);
    } catch {
      // Use a test private key for testing (not secure - only for tests!)
      deployerPrivateKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80; // Test key
      deployer = vm.addr(deployerPrivateKey);
      console.log("Using test private key for testing environment");
    }

    console.log("Deploying with account:", deployer);
    console.log("Account balance:", deployer.balance);

    vm.startBroadcast(deployerPrivateKey);

    // 1. Deploy or use existing collateral token
    if (DEPLOY_MOCK_USDC) {
      console.log("Deploying MockUSDC...");
      MockUSDC mockUSDC = new MockUSDC();
      collateralToken = address(mockUSDC);
      console.log("MockUSDC deployed at:", collateralToken);

      // Mint some tokens to deployer for testing
      mockUSDC.mint(deployer, 1_000_000e6); // 1M USDC
      console.log("Minted 1M USDC to deployer");
    } else {
      collateralToken = REAL_USDC;
      console.log("Using existing USDC at:", collateralToken);
    }

    // 2. Deploy MultiOutcomeMarketManager
    console.log("Deploying MultiOutcomeMarketManager...");
    MultiOutcomeMarketManager marketManager = new MultiOutcomeMarketManager(collateralToken);
    manager = address(marketManager);
    console.log("MultiOutcomeMarketManager deployed at:", manager);
    console.log("Token implementation deployed at:", marketManager.tokenImplementation());

    // 3. Deploy MultiOutcomeMarketRouter
    console.log("Deploying MultiOutcomeMarketRouter...");
    MultiOutcomeMarketRouter marketRouter = new MultiOutcomeMarketRouter(manager);
    router = address(marketRouter);
    console.log("MultiOutcomeMarketRouter deployed at:", router);

    vm.stopBroadcast();

    // 4. Verify deployment
    console.log("\n=== Deployment Summary ===");
    console.log("Collateral Token:", collateralToken);
    console.log("Manager:", manager);
    console.log("Router:", router);
    console.log("Deployer:", deployer);

    // Verify contracts are properly connected
    require(marketManager.collateral() == IERC20(collateralToken), "Manager collateral mismatch");
    require(marketRouter.manager() == marketManager, "Router manager mismatch");
    require(marketRouter.collateral() == IERC20(collateralToken), "Router collateral mismatch");

    console.log("All contracts deployed and verified successfully!");

    // 5. Create a test market for demonstration
    _createTestMarket();
  }

  /// @notice Creates a test market for demonstration
  function _createTestMarket() internal {
    console.log("\n=== Creating Test Market ===");

    bytes32 marketId = keccak256("test-market-deploy");
    uint8 outcomeCount = 3;
    address oracle = vm.addr(1); // Use a known test address as oracle

    MultiOutcomeMarketManager marketManager = MultiOutcomeMarketManager(manager);

    marketManager.createMarket(marketId, outcomeCount, oracle);
    console.log("Test market created with ID:", vm.toString(abi.encode(marketId)));
    console.log("Oracle:", oracle);
    console.log("Outcome count:", outcomeCount);

    // Log position token addresses
    for (uint8 i = 0; i < outcomeCount; i++) {
      address yesToken = marketManager.getPositionTokenAddress(marketId, i, true);
      address noToken = marketManager.getPositionTokenAddress(marketId, i, false);
      console.log(string(abi.encodePacked("Outcome ", vm.toString(i), " YES token:")), yesToken);
      console.log(string(abi.encodePacked("Outcome ", vm.toString(i), " NO token:")), noToken);
    }

    console.log("Test market created successfully!");
  }
}
