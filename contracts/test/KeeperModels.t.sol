// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {KeeperModels, IKeepers8} from "../src/KeeperModels.sol";
import {ModelStore} from "../src/ModelStore.sol";

interface RegistryVm {
    function prank(address sender) external;
    function warp(uint256 time) external;
    function expectRevert(bytes4 selector) external;
}

/// @dev Minimal host. Each mint or transfer starts a new tenure, including a
/// transfer back to a previous holder. Reading an unminted owner reverts.
contract MockKeeperHost is IKeepers8 {
    mapping(uint256 => address) private holders;
    mapping(uint256 => uint256) public override holderVersion;

    function ownerOf(uint256 id) external view override returns (address) {
        require(holders[id] != address(0), "unminted");
        return holders[id];
    }

    function assign(uint256 id, address owner) external {
        require(owner != address(0));
        holders[id] = owner;
        ++holderVersion[id];
    }
}

abstract contract KeeperRegistryFixture {
    RegistryVm internal constant vm = RegistryVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address internal constant A = 0x8D6B11CFdF079e27C17e05Cb7Ea81235887691c6;
    address internal constant B = address(0xb2);
    address internal constant C = address(0xc3);
    address internal constant OWNER = address(0xd4);
    address internal constant OTHER = address(0xe5);
    uint256 internal constant START = 1_700_000_000;
    bytes internal constant POLICY = hex"00abcdff";
    bytes internal constant DOC = '{"version":2}';

    MockKeeperHost internal host;
    KeeperModels internal registry;
    ModelStore internal pages;
    bytes32 internal root;
    bytes32 internal genesis;
    bytes32 internal policySHA;

    function setUp() public {
        vm.warp(START);
        host = new MockKeeperHost();
        host.assign(1, OWNER);
        host.assign(5000, OTHER);
        registry = new KeeperModels(address(host), [A, A, A]);
        pages = registry.store();
        genesis = registry.A10();
        policySHA = sha256(POLICY);
        root = leaf(0, POLICY);
        pages.append(root, 1, 0, POLICY, new bytes32[](0));
    }

    function leaf(uint32 index, bytes memory data) internal pure returns (bytes32) {
        return keccak256(bytes.concat(bytes4(index), keccak256(data)));
    }

    function policy(uint64 epoch, address proposer) internal returns (uint64) {
        bytes32 runtime = registry.release(registry.active()).runtimeSHA;
        vm.prank(proposer);
        return registry.propose(epoch, KeeperModels.Kind.Policy, root, 1, policySHA, runtime, DOC);
    }

    function approved() internal returns (uint64 number, uint48 eta) {
        number = policy(registry.epoch(), A);
        (,, eta,,,) = registry.proposals(number);
    }

    function publish() internal returns (uint64 number) {
        uint48 eta;
        (number, eta) = approved();
        vm.warp(eta);
        vm.prank(OTHER);
        registry.activate(number);
    }

    function failure(address caller, bytes4 errorCode) internal {
        vm.expectRevert(errorCode);
        vm.prank(caller);
    }

    function keyOf(uint16 id) internal view returns (bytes32 key) {
        (,, key) = registry.resolve(id);
    }
}

contract KeeperModelsGovernanceTest is KeeperRegistryFixture {
    function testCancelledProposalCannotBeReapproved() public {
        uint64 number = policy(1, A);
        failure(B, KeeperModels.Denied.selector);
        registry.cancel(number);
        vm.prank(A);
        registry.cancel(number);
        failure(A, KeeperModels.Stale.selector);
        registry.approve(number);
        vm.warp(START + 2 days);
        vm.expectRevert(KeeperModels.Stale.selector);
        registry.activate(number);
        assert(registry.active() == 1);
    }

    function testNewLayoutBundleAndDerivedPolicyCannotClaimGenesisActivations() public {
        assert(registry.usesA10Layout(1));
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Bundle, root, 1, policySHA, genesis, DOC);
        vm.prank(A);
        uint64 bundle = registry.propose(1, KeeperModels.Kind.Bundle, root, 1, policySHA, policySHA, DOC);
        vm.warp(START + 2 days);
        registry.activate(bundle);
        assert(!registry.usesA10Layout(1));
        uint64 child = policy(2, A);
        vm.warp(START + 4 days);
        registry.activate(child);
        assert(!registry.usesA10Layout(1));
        uint256 tenure = host.holderVersion(1);
        vm.prank(OWNER);
        registry.pin(1, tenure, 1);
        assert(registry.usesA10Layout(1));
        assert(!registry.usesA10Layout(5000));
    }

    function testInvalidHostAndVoters() public {
        vm.expectRevert(KeeperModels.Invalid.selector);
        new KeeperModels(address(0), [A, A, A]);
        vm.expectRevert(KeeperModels.Invalid.selector);
        new KeeperModels(address(host), [A, B, C]);
        vm.expectRevert(KeeperModels.Invalid.selector);
        new KeeperModels(address(host), [address(0),address(0),address(0)]);
        vm.expectRevert(KeeperModels.Invalid.selector);
        new KeeperModels(address(host), [A, B, A]);
        vm.expectRevert(KeeperModels.Invalid.selector);
        new KeeperModels(address(host), [A, address(0), C]);
    }

    function testGenesisAndDefaultIds() public {
        assert(registry.active() == 1 && registry.epoch() == 1 && registry.latest() == 1);
        assert(registry.seat(A) == 1 && registry.seat(B) == 0 && registry.seat(C) == 0);
        assert(registry.seat(OWNER) == 0 && address(registry.collection()) == address(host));
        assert(registry.published(1) && !registry.quarantined(1));
        KeeperModels.Release memory first = registry.release(1);
        assert(first.kind == KeeperModels.Kind.Genesis && first.count == 25_000);
        assert(first.runtimeSHA == genesis && first.payloadSHA == registry.ARCHIVE());
        assert(first.root == registry.GENESIS_ROOT() && first.weights == 1 && first.parent == 0);
        assert(registry.selected(1) == 1 && registry.selected(5000) == 1);
        assert(keyOf(1) != keyOf(5000));
        vm.expectRevert(KeeperModels.Invalid.selector);
        registry.selected(0);
        vm.expectRevert(KeeperModels.Invalid.selector);
        registry.resolve(5001);
        failure(A, KeeperModels.Stale.selector);
        registry.rollback(1);
    }

    function testOnlyDevProposesAndAutomaticallyStartsDelay() public {
        failure(OWNER, KeeperModels.Denied.selector);
        registry.propose(1, KeeperModels.Kind.Policy, root, 1, policySHA, genesis, DOC);
        uint64 number = policy(1, A);
        assert(number == 2 && registry.latest() == 2 && !registry.published(number));
        (uint64 epoch, uint48 until, uint48 eta, uint8 yes, uint8 cancel, bool closed) = registry.proposals(number);
        assert(epoch == 1 && until == START + 14 days && eta == START + 48 hours && yes == 1 && cancel == 0 && !closed);
        failure(C, KeeperModels.Denied.selector);
        registry.approve(number);
        failure(A, KeeperModels.Denied.selector);
        registry.approve(number);
        failure(OWNER, KeeperModels.Denied.selector);
        registry.cancel(number);
        vm.warp(eta - 1);
        vm.expectRevert(KeeperModels.NotReady.selector);
        registry.activate(number);
        vm.warp(eta);
        vm.prank(OTHER);
        registry.activate(number);
        assert(registry.active() == number && registry.epoch() == 2 && registry.published(number));
        vm.expectRevert(KeeperModels.Stale.selector);
        registry.activate(number);
    }

    function testFuzzSoleSignerAndActivationTime(address outsider, uint24 wait) public {
        if (outsider == A) outsider = C;
        uint256 approvedAt = START + wait;
        vm.warp(approvedAt);
        failure(outsider, KeeperModels.Denied.selector);
        registry.propose(1, KeeperModels.Kind.Policy, root, 1, policySHA, genesis, DOC);
        uint64 number = policy(1, A);
        failure(outsider, KeeperModels.Denied.selector);
        registry.cancel(number);
        (,, uint48 eta, uint8 yes,,) = registry.proposals(number);
        assert(yes == 1 && eta == approvedAt + 48 hours);
        vm.warp(eta - 1);
        vm.expectRevert(KeeperModels.NotReady.selector);
        registry.activate(number);
        vm.warp(eta);
        vm.prank(outsider);
        registry.activate(number);
        assert(registry.active() == number && registry.epoch() == 2);
        failure(outsider, KeeperModels.Denied.selector);
        registry.rollback(2);
    }

    function testConcurrentProposalsAndOldEpochBecomeStale() public {
        (uint64 first, uint48 eta) = approved();
        (uint64 second,) = approved();
        vm.warp(eta);
        registry.activate(second);
        vm.expectRevert(KeeperModels.Stale.selector);
        registry.activate(first);
        failure(A, KeeperModels.Stale.selector);
        registry.cancel(first);
        failure(B, KeeperModels.Stale.selector);
        registry.approve(first);
        failure(A, KeeperModels.Stale.selector);
        registry.propose(1, KeeperModels.Kind.Policy, root, 1, policySHA, genesis, DOC);
        assert(registry.active() == second && !registry.published(first));
    }

    function testProposalDeadlineInclusiveAndLateApprovalImpossible() public {
        uint64 exact = policy(1, A);
        uint64 late = policy(1, A);
        vm.warp(START + 14 days);
        registry.activate(exact);
        assert(registry.active() == exact);
        vm.warp(START + 14 days + 1);
        failure(A, KeeperModels.Stale.selector);
        registry.approve(late);
    }

    function testExpiredApprovalCannotActivate() public {
        (uint64 number,) = approved();
        vm.warp(START + 14 days + 1);
        vm.expectRevert(KeeperModels.Stale.selector);
        registry.activate(number);
        assert(registry.active() == 1 && !registry.published(number));
    }

    function testWithdrawBeforeAndAfterDelay() public {
        uint64 early = policy(1, A);
        vm.prank(A);
        registry.cancel(early);
        failure(B, KeeperModels.Stale.selector);
        registry.approve(early);
        (uint64 number, uint48 eta) = approved();
        vm.warp(eta);
        vm.prank(A);
        registry.cancel(number);
        (,,,, uint8 mask, bool closed) = registry.proposals(number);
        assert(mask == 1 && closed);
        failure(A, KeeperModels.Stale.selector);
        registry.cancel(number);
        vm.expectRevert(KeeperModels.Stale.selector);
        registry.activate(number);
        assert(!registry.published(number));
    }
}

contract KeeperModelsRolloutTest is KeeperRegistryFixture {
    function testOwnerPinsAndCollectionRollout() public {
        failure(OWNER, KeeperModels.Invalid.selector);
        registry.pin(0, 1, 1);
        failure(OWNER, KeeperModels.Invalid.selector);
        registry.pin(5001, 1, 1);
        failure(OTHER, KeeperModels.Denied.selector);
        registry.pin(1, 1, 1);
        failure(A, KeeperModels.Denied.selector);
        registry.pin(1, 1, 1);
        failure(OWNER, KeeperModels.Denied.selector);
        registry.pin(1, 2, 1);

        (uint64 next, uint48 eta) = approved();
        failure(OWNER, KeeperModels.Invalid.selector);
        registry.pin(1, 1, next);
        vm.prank(OWNER);
        registry.pin(1, 1, 1);
        bytes32 beforeActivation = keyOf(1);
        vm.warp(eta);
        registry.activate(next);
        assert(registry.selected(1) == 1 && registry.selected(5000) == next);
        assert(keyOf(1) != beforeActivation);
        vm.prank(OWNER);
        registry.pin(1, 1, 0);
        assert(registry.selected(1) == next);
        (uint256 tenure, uint64 pref, uint64 nonce) = registry.preference(1);
        assert(tenure == 1 && pref == 0 && nonce == 2);
        assert(host.ownerOf(1) == OWNER && host.holderVersion(1) == 1);
    }

    function testTransfersDoNotResurrectAFormerOwnersPin() public {
        uint64 current = publish();
        vm.prank(OWNER);
        registry.pin(1, 1, 1);
        bytes32 old = keyOf(1);
        assert(registry.selected(1) == 1);
        host.assign(1, OTHER);
        assert(registry.selected(1) == current && keyOf(1) != old);
        failure(OWNER, KeeperModels.Denied.selector);
        registry.pin(1, 2, 1);
        failure(OTHER, KeeperModels.Denied.selector);
        registry.pin(1, 1, 1);
        bytes32 intermediate = keyOf(1);
        host.assign(1, OWNER);
        assert(registry.selected(1) == current && keyOf(1) != intermediate);
        failure(OWNER, KeeperModels.Denied.selector);
        registry.pin(1, 1, 1);
        vm.prank(OWNER);
        registry.pin(1, 3, 1);
        assert(registry.selected(1) == 1 && keyOf(1) != old);
    }

    function testReplayKeyBindsDomainTenureEpochNonceAndManifest() public {
        uint64 number = publish();
        (uint64 releaseNo, bytes32 runtime, bytes32 key) = registry.resolve(1);
        assert(releaseNo == number && runtime == genesis);
        assert(
            key
                == keccak256(
                    abi.encode(
                        block.chainid,
                        address(registry),
                        address(host),
                        uint16(1),
                        uint64(2),
                        uint256(1),
                        uint64(0),
                        number,
                        genesis,
                        sha256(DOC)
                    )
                )
        );
        vm.prank(OWNER);
        registry.pin(1, 1, number);
        bytes32 pinned = keyOf(1);
        assert(key != pinned);
        vm.prank(OWNER);
        registry.pin(1, 1, 0);
        assert(keyOf(1) != pinned && keyOf(1) != key && registry.selected(1) == number);
    }

    function testEmergencyQuarantineAndRecovery() public {
        uint64 bad = publish();
        vm.prank(OWNER);
        registry.pin(1, 1, bad);
        bytes32 previous = keyOf(1);
        uint64 pending = policy(2, A);
        failure(OWNER, KeeperModels.Denied.selector);
        registry.rollback(2);
        failure(A, KeeperModels.Stale.selector);
        registry.rollback(1);
        failure(B, KeeperModels.Denied.selector);
        registry.rollback(2);
        assert(registry.active() == bad && !registry.quarantined(bad));
        vm.prank(A);
        registry.rollback(2);
        assert(registry.active() == 1 && registry.epoch() == 3);
        assert(registry.quarantined(bad) && registry.published(bad) && !registry.quarantined(1));
        assert(registry.selected(1) == 1 && registry.selected(5000) == 1 && keyOf(1) != previous);
        failure(B, KeeperModels.Stale.selector);
        registry.approve(pending);
        failure(A, KeeperModels.Stale.selector);
        registry.rollback(2);
        failure(OTHER, KeeperModels.Invalid.selector);
        registry.pin(5000, 1, bad);

        bytes memory replacement = hex"cd0199";
        bytes32 nextRoot = leaf(0, replacement);
        pages.append(nextRoot, 1, 0, replacement, new bytes32[](0));
        bytes32 payload = sha256(replacement);
        vm.prank(A);
        uint64 next = registry.propose(3, KeeperModels.Kind.Policy, nextRoot, 1, payload, genesis, "reviewed");
        (,, uint48 eta,,,) = registry.proposals(next);
        vm.warp(eta);
        registry.activate(next);
        assert(registry.selected(5000) == next && registry.selected(1) == 1);
        vm.prank(OWNER);
        registry.pin(1, 1, 0);
        assert(registry.selected(1) == next && registry.quarantined(bad));
    }

    function testRollbackImmediateAndCannotBeReplayed() public {
        uint64 current = publish();
        vm.prank(A);
        registry.rollback(2);
        assert(registry.active() == 1 && registry.quarantined(current));
        vm.warp(START + 3 days + 1);
        failure(A, KeeperModels.Stale.selector);
        registry.rollback(2);
    }

    function testSwitchInvalidatesOldRollbackAndPreservesUnaffectedPin() public {
        uint64 old = publish();
        vm.prank(OWNER);
        registry.pin(1, 1, old);
        (uint64 next, uint48 eta) = approved();
        vm.warp(eta);
        registry.activate(next);
        failure(A, KeeperModels.Stale.selector);
        registry.rollback(2);
        assert(registry.active() == next);
        vm.prank(A);
        registry.rollback(3);
        assert(registry.active() == 1 && registry.quarantined(next));
        assert(!registry.quarantined(old) && registry.selected(1) == old && registry.selected(5000) == 1);
    }
}

contract KeeperModelsPayloadTest is KeeperRegistryFixture {
    function testDirectPayloadAndManifestHashes() public {
        uint64 number = policy(1, A);
        KeeperModels.Release memory r = registry.release(number);
        assert(r.root == root && r.kind == KeeperModels.Kind.Policy && r.count == 1);
        assert(r.runtimeSHA == genesis && r.payloadSHA == sha256(pages.page(root, 1, 0)));
        assert(r.parent == 1 && r.weights == 1 && r.manifestSHA == sha256(DOC));
        assert(keccak256(registry.manifest(number)) == keccak256(DOC));
    }

    function testRejectInvalidPayloadKindRuntimeAndManifest() public {
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Genesis, root, 1, policySHA, genesis, DOC);
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Policy, root, 1, genesis, genesis, DOC);
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Policy, root, 1, policySHA, policySHA, DOC);
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Delta, root, 1, policySHA, bytes32(0), DOC);
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Delta, root, 1, bytes32(0), genesis, DOC);
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Full, root, 1, policySHA, policySHA, DOC);
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Policy, root, 1, policySHA, genesis, "");
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Policy, root, 1, policySHA, genesis, new bytes(4097));
        assert(registry.latest() == 1);
        bytes memory maxDoc = new bytes(4096);
        maxDoc[4095] = 0xff;
        vm.prank(A);
        uint64 number = registry.propose(1, KeeperModels.Kind.Policy, root, 1, policySHA, genesis, maxDoc);
        assert(registry.release(number).manifestSHA == sha256(maxDoc));
    }

    function testTwoPageDeltaRolloutThenPolicyInheritsWeights() public {
        bytes memory first = hex"000102";
        bytes memory last = hex"ff000304";
        bytes32 left = leaf(0, first);
        bytes32 right = leaf(1, last);
        bytes32 tree = keccak256(abi.encode(left, right));
        bytes32 payload = sha256(bytes.concat(first, last));
        bytes32 runtime = sha256("reconstructed weights");
        bytes32[] memory path = new bytes32[](1);
        path[0] = left;
        pages.append(tree, 2, 1, last, path);
        failure(A, KeeperModels.NotReady.selector);
        registry.propose(1, KeeperModels.Kind.Delta, tree, 2, payload, runtime, DOC);
        path[0] = right;
        pages.append(tree, 2, 0, first, path);
        assert(pages.size(tree, 2) == first.length + last.length);
        failure(A, KeeperModels.Invalid.selector);
        registry.propose(1, KeeperModels.Kind.Policy, tree, 2, payload, genesis, DOC);
        vm.prank(A);
        uint64 number = registry.propose(1, KeeperModels.Kind.Delta, tree, 2, payload, runtime, DOC);
        KeeperModels.Release memory delta = registry.release(number);
        // Reviewers and clients independently reassemble multi-page payloads.
        assert(delta.payloadSHA == sha256(bytes.concat(pages.page(tree, 2, 0), pages.page(tree, 2, 1))));
        assert(delta.root == tree && delta.parent == 1 && delta.weights == number && delta.count == 2);
        vm.warp(START + 2 days);
        registry.activate(number);
        (uint64 current, bytes32 resolved,) = registry.resolve(1);
        assert(current == number && resolved == runtime);
        uint64 next = publish();
        KeeperModels.Release memory followup = registry.release(next);
        assert(followup.parent == number && followup.weights == number && followup.runtimeSHA == runtime);
        assert(registry.selected(1) == next && registry.selected(5000) == next);
    }
}

