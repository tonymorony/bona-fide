// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BonaFideEscrowV2} from "../src/BonaFideEscrowV2.sol";
import {DeployEscrowV2} from "../script/DeployEscrowV2.s.sol";

contract DeployEscrowV2Test is Test {
    IERC20 internal constant ARC_USDC = IERC20(0x3600000000000000000000000000000000000000);

    DeployEscrowV2 internal script;
    address internal keeper = makeAddr("keeper");
    address internal sink = makeAddr("router");

    function setUp() public {
        script = new DeployEscrowV2();
        vm.etch(sink, hex"00");
    }

    function test_deploy_onArcTestnetDeploysOnlyTheEscrowWithTheGivenSink() public {
        vm.chainId(5042002);
        uint64 nonce = vm.getNonce(DEFAULT_SENDER);

        BonaFideEscrowV2 escrow = script.deploy(_params(keeper, sink), false);

        assertEq(address(escrow), vm.computeCreateAddress(DEFAULT_SENDER, nonce));
        assertEq(vm.getNonce(DEFAULT_SENDER), nonce + 1);
        assertEq(address(escrow.usdc()), address(ARC_USDC));
        assertEq(escrow.keeper(), keeper);
        assertEq(escrow.forfeitSink(), sink);
        assertEq(escrow.bindingDelay(), 86400);
        assertEq(escrow.maxAmount(), 50e6);
    }

    function test_deploy_revertsWhenTheSinkHasNoCode() public {
        address nobody = makeAddr("nobody");

        vm.expectRevert(abi.encodeWithSelector(DeployEscrowV2.ForfeitSinkHasNoCode.selector, nobody));
        script.deploy(_params(keeper, nobody), false);
    }

    function test_deploy_revertsWhenTheKeeperIsTheSink() public {
        vm.expectRevert(BonaFideEscrowV2.ForfeitSinkIsKeeper.selector);
        script.deploy(_params(sink, sink), false);
    }

    function test_deploy_revertsOnABindingDelayAboveTheBound() public {
        DeployEscrowV2.Params memory p = _params(keeper, sink);
        p.bindingDelay = 31 days;

        vm.expectRevert(BonaFideEscrowV2.BindingDelayTooLong.selector);
        script.deploy(p, false);
    }

    function test_deploy_onArcMainnetRevertsWithoutConfirmation() public {
        vm.chainId(5042);

        vm.expectRevert(DeployEscrowV2.MainnetNotConfirmed.selector);
        script.deploy(_params(keeper, sink), false);
    }

    function test_deploy_onArcMainnetProceedsWithConfirmation() public {
        vm.chainId(5042);

        BonaFideEscrowV2 escrow = script.deploy(_params(keeper, sink), true);

        assertEq(escrow.forfeitSink(), sink);
    }

    function _params(address keeper_, address sink_) internal pure returns (DeployEscrowV2.Params memory) {
        return DeployEscrowV2.Params({
            usdc: ARC_USDC, keeper: keeper_, forfeitSink: sink_, bindingDelay: 86400, maxAmount: 50e6
        });
    }
}
