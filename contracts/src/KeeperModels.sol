// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {ModelStore} from "./ModelStore.sol";

interface IKeepers8 {
    function ownerOf(uint256 id) external view returns (address);
    function holderVersion(uint256 id) external view returns (uint256);
}

/// This registry changes only advisory model identifiers. No delegatecall, arbitrary
/// call target, NFT permissions, token allowance, mint, payout or escrow interface.
contract KeeperModels {
    enum Kind {
        Genesis,
        Policy,
        Delta,
        Full,
        // Inert, separately reviewed future-model archives. A new reader is required.
        Bundle
    }

    struct Release {
        Kind kind;
        uint32 count;
        bytes32 root;
        bytes32 payloadSHA;
        bytes32 runtimeSHA;
        bytes32 manifestSHA;
        uint64 weights;
        uint64 parent;
    }

    struct Vote {
        uint64 epoch;
        uint48 until;
        uint48 eta;
        uint8 yes;
        uint8 cancel;
        bool closed;
    }

    struct Preference {
        uint256 tenure;
        uint64 number;
        uint64 nonce;
    }
    error Invalid();
    error Denied();
    error NotReady();
    error Stale();
    event Proposed(
        uint64 indexed number, uint64 indexed parent, bytes32 indexed root, bytes32 manifestSHA, uint48 expires
    );
    event Approved(uint64 indexed number, address indexed signer, uint48 eta);
    event Cancelled(uint64 indexed number);
    event Switched(uint64 indexed number, uint64 indexed epoch, bytes32 runtimeSHA);
    event Pinned(uint16 indexed id, uint64 indexed number, uint256 tenure, uint64 nonce);
    event EmergencyVote(uint64 indexed epoch, address signer);
    event Quarantined(uint64 indexed number);
    uint48 public constant DELAY = 48 hours;
    uint48 public constant PROPOSAL_LIFE = 14 days;
    bytes32 public constant A10 = 0xda6b65ba92b300d90cca33e641ef811900123cb2ed0b69e713e8d8f51fc6adeb;
    bytes32 public constant ARCHIVE = 0x5c6b4deece9227af42320389fa6d40c3bbe66e3a19b8ead3dcef160df21d9b13;
    bytes32 public constant GENESIS_ROOT = 0x2917daee309771157c704aa3100dc22086206952292318eae09a90ddbfbb62ef;
    IKeepers8 public immutable collection;
    ModelStore public immutable store;
    mapping(address => uint8) public seat;
    mapping(uint64 => Release) private releases;
    mapping(uint64 => bytes) public manifest;
    mapping(uint64 => Vote) public proposals;
    mapping(uint64 => bool) public published;
    mapping(uint64 => bool) public quarantined;
    mapping(uint16 => Preference) public preference;
    uint64 public active = 1;
    uint64 public epoch = 1;
    uint64 public latest = 1;

    constructor(address host, address[3] memory voters) {
        if (host == address(0)) revert Invalid();
        collection = IKeepers8(host);
        // Three array entries are retained for constructor ABI compatibility.
        if (voters[0] == address(0) || voters[0] != voters[1] || voters[0] != voters[2]) revert Invalid();
        seat[voters[0]] = 1;
        store = new ModelStore();
        releases[1] = Release(Kind.Genesis, 25000, GENESIS_ROOT, ARCHIVE, A10, 0, 1, 0);
        published[1] = true;
    }

    function release(uint64 n) external view returns (Release memory) {
        return releases[n];
    }

    function _vote() private view returns (uint8 b) {
        b = seat[msg.sender];
        if (b == 0) revert Denied();
    }

    // The sole authority signs propose directly. The delay cannot be bypassed.
    // SHA commitments for multi-page data must also be recomputed by reviewers and each client.
    function propose(
        uint64 expectedEpoch,
        Kind kind,
        bytes32 root,
        uint32 count,
        bytes32 payload,
        bytes32 runtime,
        bytes calldata document
    ) external returns (uint64 n) {
        uint8 signer = _vote();
        if (expectedEpoch != epoch) revert Stale();
        if (kind == Kind.Genesis || runtime == 0 || payload == 0 || document.length == 0 || document.length > 4096) {
            revert Invalid();
        }
        if (!store.complete(root, count)) revert NotReady();
        if (count == 1 && sha256(store.page(root, count, 0)) != payload) revert Invalid();
        // A bundle's identifier is its content hash. No code or call address is accepted.
        if (kind == Kind.Bundle && payload != runtime) revert Invalid();
        if (kind == Kind.Policy && (count != 1 || runtime != releases[active].runtimeSHA)) revert Invalid();
        if (
            kind == Kind.Full
                && (payload != runtime
                    || count != 37641
                    || store.size(root, count) != 903374664
                    || store.page(root, count, count - 1).length != 903374664 % 24000)
        ) revert Invalid();
        n = ++latest;
        bytes32 h = sha256(document);
        releases[n] =
            Release(kind, count, root, payload, runtime, h, kind == Kind.Policy ? releases[active].weights : n, active);
        manifest[n] = document;
        uint48 until = uint48(block.timestamp) + PROPOSAL_LIFE;
        uint48 eta = uint48(block.timestamp) + DELAY;
        proposals[n] = Vote(epoch, until, eta, signer, 0, false);
        emit Proposed(n, active, root, h, until);
        emit Approved(n, msg.sender, eta);
    }

    function _pending(Vote storage v) private view {
        if (v.closed || v.epoch != epoch || block.timestamp > v.until) revert Stale();
    }

    /// The proposing transaction already recorded the only vote. Keep the
    /// legacy selector and reject duplicates or attempts by a second voter.
    function approve(uint64 n) external {
        _pending(proposals[n]);
        revert Denied();
    }

    function cancel(uint64 n) external {
        Vote storage v = proposals[n];
        _pending(v);
        v.cancel = _vote();
        v.closed = true;
        emit Cancelled(n);
    }

    function _switch(uint64 n) private {
        active = n;
        ++epoch;
        emit Switched(n, epoch, releases[n].runtimeSHA);
    }

    function activate(uint64 n) external {
        Vote storage v = proposals[n];
        _pending(v);
        if (v.eta == 0 || block.timestamp < v.eta || v.yes != 1) revert NotReady();
        v.closed = true;
        published[n] = true;
        _switch(n);
    }

    // Emergency power can only return everyone following the affected release to immutable A10.
    function rollback(uint64 expectedEpoch) external {
        _vote();
        if (epoch != expectedEpoch || active == 1) revert Stale();
        emit EmergencyVote(epoch, msg.sender);
        quarantined[active] = true;
        emit Quarantined(active);
        _switch(1);
    }

    /// n=0 follows the collection. Only the current NFT owner can pin a published release.
    function pin(uint16 id, uint256 tenure, uint64 n) external {
        if (id == 0 || id > 5000 || (n != 0 && (!published[n] || quarantined[n]))) revert Invalid();
        if (collection.ownerOf(id) != msg.sender || tenure != collection.holderVersion(id)) revert Denied();
        Preference storage p = preference[id];
        p.tenure = tenure;
        p.number = n;
        ++p.nonce;
        emit Pinned(id, n, tenure, p.nonce);
    }

    function selected(uint16 id) public view returns (uint64 n) {
        if (id == 0 || id > 5000) revert Invalid();
        Preference memory p = preference[id];
        if (p.number == 0 || p.tenure != collection.holderVersion(id)) return active;
        return quarantined[p.number] ? 1 : p.number;
    }

    /// Unknown layouts cannot claim A10-specific usage even if a policy inherits their data.
    function usesA10Layout(uint16 id) external view returns (bool) {
        return releases[releases[selected(id)].weights].kind != Kind.Bundle;
    }

    function resolve(uint16 id) external view returns (uint64 number, bytes32 runtimeSHA, bytes32 key) {
        number = selected(id);
        runtimeSHA = releases[number].runtimeSHA;
        key = keccak256(
            abi.encode(
                block.chainid,
                address(this),
                address(collection),
                id,
                epoch,
                collection.holderVersion(id),
                preference[id].nonce,
                number,
                runtimeSHA,
                releases[number].manifestSHA
            )
        );
    }
}
