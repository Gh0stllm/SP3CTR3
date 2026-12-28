// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

// Inherit in TaskDesk. Preserve the original allow, revoke, used and daily limits.
// An annotation or a chat reply is never an authorization.
abstract contract KeeperPolicy {
    bytes32 public constant A10_RUNTIME_SHA256 =
        0xda6b65ba92b300d90cca33e641ef811900123cb2ed0b69e713e8d8f51fc6adeb;

    error NotKeeperOwner();
    error InvalidKeeperWork();
    error WorkersPaused();
    error StaleWorkerGrant();

    struct Guard {
        uint256 epoch;
        uint256 pausedAtVersion;
        bool paused;
    }

    struct Binding {
        uint256 epoch;
        uint256 holderVersion;
        address owner;
        uint64 until;
        bytes32 inputHash;
        address worker;
    }

    mapping(uint16 => Guard) private _guards;
    mapping(bytes32 => Binding) private _bindings;

    event WorkerStatus(uint16 indexed keeper, uint256 indexed version,
                       uint256 epoch, bool paused);
    event BoundWork(uint16 indexed keeper, bytes32 indexed terms,
                    address indexed worker, uint64 until, bytes32 inputHash);

    function _authority(uint16 id) internal view virtual
        returns (address owner, uint256 version);

    function _requireId(uint16 id) private pure {
        if (id == 0 || id > 5000) revert InvalidKeeperWork();
    }

    function _currentOwner(uint16 id) private view
        returns (address owner, uint256 version)
    {
        _requireId(id);
        (owner, version) = _authority(id);
        if (owner == address(0) || msg.sender != owner) revert NotKeeperOwner();
    }

    function _bindingKey(uint16 id, bytes32 terms) private view returns (bytes32) {
        return keccak256(abi.encode(address(this), block.chainid, id, terms));
    }

    function workerStatus(uint16 id) public view
        returns (uint256 epoch, bool paused)
    {
        _requireId(id);
        (, uint256 version) = _authority(id);
        Guard storage g = _guards[id];
        return (g.epoch, g.paused && g.pausedAtVersion == version);
    }

    // Pausing cancels all older grants. Resuming never restores them.
    // A pause from a previous NFT owner does not bind a buyer.
    function setWorkersPaused(uint16 id, bool paused) external {
        (, uint256 version) = _currentOwner(id);
        Guard storage g = _guards[id];
        if (paused) ++g.epoch;
        g.paused = paused;
        g.pausedAtVersion = version;
        emit WorkerStatus(id, version, g.epoch, paused);
    }

    function _invalidateWorkers(uint16 id) internal {
        (, uint256 version) = _currentOwner(id);
        Guard storage g = _guards[id];
        ++g.epoch;
        emit WorkerStatus(id, version, g.epoch, g.paused && g.pausedAtVersion == version);
    }

    // Call only at the end of the existing owner-authorized allow().
    function _bindWork(uint16 id, bytes32 terms, bytes32 inputHash,
                       address worker, uint256 until) internal {
        (address owner, uint256 version) = _currentOwner(id);
        (uint256 epoch, bool paused) = workerStatus(id);
        if (paused) revert WorkersPaused();
        if (terms == 0 || inputHash == 0 || worker == address(0) ||
            worker == owner || until <= block.timestamp ||
            until > block.timestamp + 1 hours || until > type(uint64).max)
            revert InvalidKeeperWork();

        _bindings[_bindingKey(id, terms)] =
            Binding(epoch, version, owner, uint64(until), inputHash, worker);
        emit BoundWork(id, terms, worker, uint64(until), inputHash);
    }

    function _unbindWork(uint16 id, bytes32 terms) internal {
        _currentOwner(id);
        delete _bindings[_bindingKey(id, terms)];
    }

    function workerLive(uint16 id,bytes32 terms,address worker,bytes32 inputHash) public view returns(bool) {
        _requireId(id);
        (address owner,uint256 version)=_authority(id);
        Binding storage b=_bindings[_bindingKey(id,terms)];
        Guard storage g=_guards[id];
        return !(g.paused&&g.pausedAtVersion==version)&&b.epoch==g.epoch&&b.owner==owner&&
               b.holderVersion==version&&b.worker==worker&&b.inputHash==inputHash&&block.timestamp<b.until;
    }
    // Invoke in perform(), before the existing nonce mark and _work().
    // A failed check or a reverting computation rolls all state back.
    function _guardWork(uint16 id, bytes32 terms, uint256 version,
                        uint8 service, bytes calldata input) internal {
        _requireId(id);
        if (terms == 0 || input.length == 0 || input.length > 1088 ||
            service != (id - 1) % 8) revert InvalidKeeperWork();

        (address owner, uint256 liveVersion) = _authority(id);
        if (owner == address(0) || liveVersion != version) revert StaleWorkerGrant();
        bytes32 key = _bindingKey(id, terms);
        if (msg.sender != owner) {
            Guard storage g = _guards[id];
            if (g.paused && g.pausedAtVersion == version) revert WorkersPaused();
            Binding storage b = _bindings[key];
            if (b.owner != owner || b.worker != msg.sender ||
                b.holderVersion != version || b.epoch != g.epoch ||
                block.timestamp >= b.until || b.inputHash != keccak256(input))
                revert StaleWorkerGrant();
        }
        // Direct owner work still goes through TaskDesk.used and Guild settlement.
        delete _bindings[key];
    }
}
