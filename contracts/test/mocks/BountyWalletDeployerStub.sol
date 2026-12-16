// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BountyWallet} from "../../src/BountyWallet.sol";
import {IBountyWalletDeployer} from "../../src/interfaces/IBountyWalletDeployer.sol";

/// @dev Deploys a BountyWallet with any parameters, including the zero addresses the real factory refuses, so a
/// test can reach the wallet's own check.
contract BountyWalletDeployerStub is IBountyWalletDeployer {
    IERC20 public usdc;
    address public keeper;
    address private _owner;

    function parameters() external view returns (bytes32, address, uint256, uint256, uint32) {
        return (keccak256("github:tonymorony/stub"), _owner, 10e6, 50e6, 7 days);
    }

    function deploy(IERC20 usdc_, address keeper_, address owner_) external returns (BountyWallet) {
        usdc = usdc_;
        keeper = keeper_;
        _owner = owner_;
        return new BountyWallet();
    }
}
