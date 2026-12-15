// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {BonaFideEscrowV2} from "../src/BonaFideEscrowV2.sol";

/// @notice Deploys `BonaFideEscrowV2` alone, with the Forfeit sink set to a Charity router that already exists.
/// It reads USDC, KEEPER, FORFEIT_SINK, BINDING_DELAY (default 86400) and MAX_AMOUNT (default 50000000).
contract DeployEscrowV2 is Script {
    struct Params {
        IERC20 usdc;
        address keeper;
        address forfeitSink;
        uint64 bindingDelay;
        uint256 maxAmount;
    }

    uint256 public constant ARC_MAINNET_CHAIN_ID = 5042;
    uint256 public constant DEFAULT_BINDING_DELAY = 86400;
    uint256 public constant DEFAULT_MAX_AMOUNT = 50e6;

    error MainnetNotConfirmed();
    error ForfeitSinkHasNoCode(address sink);

    function run() external returns (BonaFideEscrowV2) {
        return deploy(
            Params({
                usdc: IERC20(vm.envAddress("USDC")),
                keeper: vm.envAddress("KEEPER"),
                forfeitSink: vm.envAddress("FORFEIT_SINK"),
                bindingDelay: SafeCast.toUint64(vm.envOr("BINDING_DELAY", DEFAULT_BINDING_DELAY)),
                maxAmount: vm.envOr("MAX_AMOUNT", DEFAULT_MAX_AMOUNT)
            }),
            keccak256(bytes(vm.envOr("CONFIRM_MAINNET", string("")))) == keccak256("yes")
        );
    }

    function deploy(Params memory p, bool mainnetConfirmed) public returns (BonaFideEscrowV2 escrow) {
        if (block.chainid == ARC_MAINNET_CHAIN_ID && !mainnetConfirmed) revert MainnetNotConfirmed();
        if (p.forfeitSink.code.length == 0) revert ForfeitSinkHasNoCode(p.forfeitSink);
        vm.startBroadcast();
        escrow = new BonaFideEscrowV2(p.usdc, p.keeper, p.forfeitSink, p.bindingDelay, p.maxAmount);
        vm.stopBroadcast();

        console.log("chain id         ", block.chainid);
        console.log("escrow v2        ", address(escrow));
        console.log("forfeit sink     ", p.forfeitSink);
        console.log("usdc             ", address(p.usdc));
        console.log("keeper           ", p.keeper);
        console.log("binding delay    ", p.bindingDelay);
        console.log("max amount       ", p.maxAmount);
    }
}
