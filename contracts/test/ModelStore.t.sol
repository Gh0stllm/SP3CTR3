// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ModelStore, ModelStorePage} from "../src/ModelStore.sol";

contract IndependentPageUploader {
    function upload(
        ModelStore store,
        bytes32 root,
        uint32 count,
        uint32 index,
        bytes calldata data,
        bytes32[] calldata path
    ) external {
        store.append(root, count, index, data, path);
    }
}

contract ModelStoreTest {
    ModelStore private immutable store = new ModelStore();
    uint32 private constant LIMIT = 1_048_576;

    // Reference tree uses fixed byte concatenation for leaves and the standard
    // ABI encoding of two 32-byte words for branches.
    function leaf(uint32 index, bytes memory data) private pure returns (bytes32) {
        return keccak256(bytes.concat(bytes4(index), keccak256(data)));
    }

    function pair(bytes32 left, bytes32 right) private pure returns (bytes32) {
        return keccak256(abi.encode(left, right));
    }

    function reject(bytes32 root, uint32 count, uint32 index, bytes memory data, bytes32[] memory path, bytes4 expected)
        private
    {
        uint32 beforeUpload = store.stored(root, count);
        try store.append(root, count, index, data, path) {
            revert("accepted invalid upload");
        } catch (bytes memory reason) {
            assert(reason.length == 4 && bytes4(reason) == expected);
        }
        assert(store.stored(root, count) == beforeUpload);
    }

    function testSinglePageAndDuplicateRejection() public {
        bytes memory data = hex"00";
        bytes32 root = leaf(0, data);
        bytes32[] memory path = new bytes32[](0);
        assert(!store.complete(root, 1));
        try store.page(root, 1, 0) {
            revert("missing page returned");
        } catch (bytes memory reason) {
            assert(bytes4(reason) == ModelStore.MissingPage.selector);
        }
        reject(root, 1, 0, data, new bytes32[](1), ModelStore.InvalidProof.selector);
        store.append(root, 1, 0, data, path);
        assert(store.complete(root, 1) && store.stored(root, 1) == 1);
        reject(root, 1, 0, data, path, ModelStore.AlreadyStored.selector);
        reject(root, 1, 0, hex"ff", path, ModelStore.AlreadyStored.selector);
        assert(keccak256(store.page(root, 1, 0)) == keccak256(data));
        assert(!store.complete(root, 2) && !store.complete(leaf(0, hex"ff"), 1));
    }

    function testStopPrefixAndMaxPageRoundTrip() public {
        bytes memory data = new bytes(24_000);
        data[0] = 0xef;
        data[1] = 0xff;
        data[12_000] = 0x23;
        data[23_999] = 0x7c;
        bytes32 root = leaf(0, data);
        store.append(root, 1, 0, data, new bytes32[](0));
        bytes memory result = store.page(root, 1, 0);
        assert(result.length == 24_000 && keccak256(result) == keccak256(data));

        address pointer = address(new ModelStorePage(data));
        assert(pointer.code.length == 24_001);
        assert(keccak256(pointer.code) == keccak256(bytes.concat(hex"00", data)));
        (bool ok, bytes memory output) = pointer.staticcall(hex"deadbeef");
        assert(ok && output.length == 0);
    }

    function testInvalidBounds() public {
        bytes32 root = leaf(0, hex"41");
        bytes32[] memory path = new bytes32[](0);
        assert(!store.complete(root, 0) && !store.complete(root, LIMIT + 1) && !store.complete(bytes32(0), 1));
        reject(bytes32(0), 1, 0, hex"41", path, ModelStore.InvalidModel.selector);
        reject(root, 0, 0, hex"41", path, ModelStore.InvalidModel.selector);
        reject(root, LIMIT + 1, 0, hex"41", path, ModelStore.InvalidModel.selector);
        reject(root, 1, 1, hex"41", path, ModelStore.InvalidIndex.selector);
        reject(root, 1, 0, hex"", path, ModelStore.InvalidSize.selector);
        reject(root, 1, 0, new bytes(24_001), path, ModelStore.InvalidSize.selector);
        try store.page(root, 1, 1) {
            revert("out-of-bounds read");
        } catch (bytes memory reason) {
            assert(bytes4(reason) == ModelStore.InvalidIndex.selector);
        }
    }

    function testMaximumCountAndExactHeight() public {
        // At the last occupied position in a perfect tree, all siblings are left children.
        bytes32[] memory path = new bytes32[](20);
        bytes32 root = leaf(LIMIT - 1, hex"ab");
        for (uint256 i = 0; i < path.length; ++i) {
            path[i] = keccak256(abi.encode(i));
            root = pair(path[i], root);
        }
        reject(root, LIMIT, LIMIT - 1, hex"ab", new bytes32[](19), ModelStore.InvalidProof.selector);
        reject(root, LIMIT, LIMIT - 1, hex"ab", new bytes32[](21), ModelStore.InvalidProof.selector);
        store.append(root, LIMIT, LIMIT - 1, hex"ab", path);
        assert(store.stored(root, LIMIT) == 1 && !store.complete(root, LIMIT));
        assert(keccak256(store.page(root, LIMIT, LIMIT - 1)) == keccak256(hex"ab"));
    }

    function testThreePagesOutOfOrderAcrossUploaders() public {
        bytes32 a = leaf(0, "A");
        bytes32 b = leaf(1, "B");
        bytes32 c = leaf(2, "C");
        bytes32 left = pair(a, b);
        bytes32 right = pair(c, bytes32(0));
        bytes32 root = pair(left, right);
        bytes32[] memory path = new bytes32[](2);
        path[0] = a;
        path[1] = right;
        reject(root, 3, 1, "wrong", path, ModelStore.InvalidProof.selector);
        reject(root, 3, 0, "B", path, ModelStore.InvalidProof.selector);
        reject(pair(right, left), 3, 1, "B", path, ModelStore.InvalidProof.selector);
        store.append(root, 3, 1, "B", path);
        assert(store.stored(root, 3) == 1 && !store.complete(root, 3));

        // Same root and path at the same height, different claimed count.
        store.append(root, 4, 1, "B", path);
        assert(store.stored(root, 3) == 1 && store.stored(root, 4) == 1);
        path[0] = bytes32(0);
        path[1] = left;
        new IndependentPageUploader().upload(store, root, 3, 2, "C", path);
        assert(store.stored(root, 3) == 2 && !store.complete(root, 3));
        path[0] = b;
        path[1] = right;
        store.append(root, 3, 0, "A", path);
        assert(store.complete(root, 3) && !store.complete(root, 4));
        assert(keccak256(store.page(root, 3, 0)) == keccak256("A"));
        assert(keccak256(store.page(root, 3, 1)) == keccak256("B"));
        assert(keccak256(store.page(root, 3, 2)) == keccak256("C"));
    }

    function testNoncanonicalPaddingCannotComplete() public {
        bytes32 a = leaf(0, "A");
        bytes32 b = leaf(1, "B");
        bytes32 c = leaf(2, "C");
        bytes32 extra = leaf(3, "D");
        bytes32 root = pair(pair(a, b), pair(c, extra));
        bytes32[] memory path = new bytes32[](2);
        path[0] = b;
        path[1] = pair(c, extra);
        store.append(root, 3, 0, "A", path);
        path[0] = a;
        store.append(root, 3, 1, "B", path);
        path[0] = extra;
        path[1] = pair(a, b);
        reject(root, 3, 2, "C", path, ModelStore.InvalidProof.selector);
        assert(store.stored(root, 3) == 2 && !store.complete(root, 3));
    }

    function testHigherPaddingMustHashEmptyChildren() public {
        bytes32 left = pair(pair(leaf(0, "A"), leaf(1, "B")), pair(leaf(2, "C"), leaf(3, "D")));
        bytes32 branch = pair(leaf(4, "E"), bytes32(0));
        bytes32[] memory path = new bytes32[](3);
        path[2] = left;
        bytes32 root = pair(left, pair(branch, bytes32(0)));
        reject(root, 5, 4, "E", path, ModelStore.InvalidProof.selector);
        path[1] = pair(bytes32(0), bytes32(0));
        root = pair(left, pair(branch, path[1]));
        store.append(root, 5, 4, "E", path);
        assert(store.stored(root, 5) == 1 && !store.complete(root, 5));
    }

    function testFuzzReferenceTree(uint8 seed, bytes32 payload) public {
        uint32 count = 1 + uint32(seed % 16);
        uint256 capacity = 1;
        uint256 height = 0;
        while (capacity < count) {
            capacity *= 2;
            ++height;
        }
        // Build a complete binary tree in a one-indexed array, leaving the
        // unoccupied suffix of the bottom row initialized to zero.
        bytes32[] memory tree = new bytes32[](2 * capacity);
        for (uint32 i = 0; i < count; ++i) {
            tree[capacity + i] = leaf(i, abi.encode(payload, i));
        }
        for (uint256 i = capacity - 1; i > 0; --i) {
            tree[i] = pair(tree[2 * i], tree[2 * i + 1]);
        }
        bytes32[] memory path = new bytes32[](height);
        for (uint32 remaining = count; remaining != 0; --remaining) {
            uint32 index = remaining - 1;
            uint256 cursor = capacity + index;
            for (uint256 i = 0; i < height; ++i) {
                path[i] = tree[cursor % 2 == 0 ? cursor + 1 : cursor - 1];
                cursor /= 2;
            }
            bytes memory data = abi.encode(payload, index);
            store.append(tree[1], count, index, data, path);
            assert(store.stored(tree[1], count) == count - index);
            assert(store.complete(tree[1], count) == (index == 0));
            assert(keccak256(store.page(tree[1], count, index)) == keccak256(data));
        }
    }
}
