// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @dev Its deployed code is STOP followed by the exact page bytes. The data
/// cannot execute, even if an arbitrary caller invokes the page directly.
contract ModelStorePage {
    constructor(bytes memory data) {
        bytes memory code = bytes.concat(hex"00", data);
        assembly ("memory-safe") {
            return(add(code, 32), mload(code))
        }
    }
}

/// @notice Permissionless, append-only storage for positional Merkle model pages.
/// @dev A model is identified by BOTH root and page count. Uploads can arrive
/// in any order. Consumers should check complete before adopting a model.
contract ModelStore {
    uint32 private constant MAX_PAGES = 1 << 20;
    uint256 private constant MAX_BYTES = 24_000;

    error InvalidModel();
    error InvalidIndex();
    error InvalidSize();
    error InvalidProof();
    error AlreadyStored();
    error MissingPage();

    event PageStored(bytes32 indexed root, uint32 indexed count, uint32 indexed index, address pointer);

    struct Model {
        uint32 uploaded;
        uint64 size;
        mapping(uint32 => address) pages;
    }

    mapping(bytes32 => mapping(uint32 => Model)) private models;

    function append(bytes32 root, uint32 count, uint32 index, bytes calldata data, bytes32[] calldata siblings)
        external
    {
        if (!_valid(root, count)) revert InvalidModel();
        if (index >= count) revert InvalidIndex();
        if (data.length == 0 || data.length > MAX_BYTES) revert InvalidSize();
        Model storage model = models[root][count];
        if (model.pages[index] != address(0)) revert AlreadyStored();

        bytes32 leaf = keccak256(abi.encodePacked(index, keccak256(data)));
        _verify(root, count, index, leaf, siblings);

        // This fixed constructor only returns code and cannot call back.
        address pointer = address(new ModelStorePage(data));
        model.pages[index] = pointer;
        ++model.uploaded;
        model.size += uint64(data.length);
        emit PageStored(root, count, index, pointer);
    }

    function complete(bytes32 root, uint32 count) external view returns (bool) {
        return _valid(root, count) && models[root][count].uploaded == count;
    }

    function size(bytes32 root, uint32 count) external view returns (uint64) {
        return models[root][count].size;
    }

    function stored(bytes32 root, uint32 count) external view returns (uint32) {
        return models[root][count].uploaded;
    }

    function page(bytes32 root, uint32 count, uint32 index) external view returns (bytes memory data) {
        if (!_valid(root, count)) revert InvalidModel();
        if (index >= count) revert InvalidIndex();
        address pointer = models[root][count].pages[index];
        if (pointer == address(0)) revert MissingPage();

        uint256 pageSize = pointer.code.length - 1;
        data = new bytes(pageSize);
        assembly ("memory-safe") {
            extcodecopy(pointer, add(data, 32), 1, pageSize)
        }
    }

    function _valid(bytes32 root, uint32 count) private pure returns (bool) {
        return root != bytes32(0) && count != 0 && count <= MAX_PAGES;
    }

    function _verify(bytes32 root, uint32 width, uint32 index, bytes32 node, bytes32[] calldata siblings) private pure {
        // Width counts occupied nodes at this height. A sibling outside it
        // must be the canonical empty subtree. The rightmost page verifies
        // the entire padded suffix before the model can become complete.
        bytes32 empty = bytes32(0);
        uint256 level = 0;
        while (width > 1) {
            if (level >= siblings.length) revert InvalidProof();
            bytes32 sibling = siblings[level];
            if ((index ^ 1) >= width && sibling != empty) revert InvalidProof();
            node = (index & 1) == 0
                ? keccak256(abi.encodePacked(node, sibling))
                : keccak256(abi.encodePacked(sibling, node));
            empty = keccak256(abi.encodePacked(empty, empty));
            width = (width + 1) >> 1;
            index >>= 1;
            ++level;
        }
        if (level != siblings.length || node != root) revert InvalidProof();
    }
}
