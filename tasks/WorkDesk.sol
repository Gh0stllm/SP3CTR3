// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

interface IWorkKeepers {
    function ownerOf(uint256 id) external view returns (address);
    function holderVersion(uint256 id) external view returns (uint256);
}

abstract contract GuildTools {
    error InvalidInput();
    function _work(uint8 service, bytes calldata input) internal pure returns (bytes memory) {
        // Archivist and Linguist receive the original bytes, without ABI wrapping.
        if (service == 2 || service == 3) {
            if (input.length > 256) revert InvalidInput();
            if (service == 2) return abi.encode(keccak256(input));
            uint256 words;
            bool inside;
            for (uint256 i; i < input.length; ++i) {
                uint8 c = uint8(input[i]);
                if (c < 32 || c > 126) revert InvalidInput();
                if (c != 32 && !inside) ++words;
                inside = c != 32;
            }
            if (words == 0) revert InvalidInput();
            return abi.encode(words);
        }

        // Enforce one canonical uint256[] encoding, bounded before allocation.
        if (input.length < 96 || input.length % 32 != 0 ||
            uint256(bytes32(input[:32])) != 32 ||
            uint256(bytes32(input[32:64])) != input.length / 32 - 2) revert InvalidInput();
        uint256[] memory a = abi.decode(input, (uint256[]));
        uint256 n = a.length;
        for (uint256 i; i < n; ++i) {
            if (a[i] > 1e12 || ((service == 4 || service == 5 || service == 7) && a[i] == 0)) {
                revert InvalidInput();
            }
        }
        if (service == 0) {
            uint256 total;
            for (uint256 i; i < n; ++i) total += a[i];
            return abi.encode(total); // hundredths
        }
        if (service == 1 || service == 6) {
            // Descending insertion sort on at most 32 scores. Keep ties.
            for (uint256 i = 1; i < n; ++i) {
                uint256 score = a[i];
                uint256 j = i;
                while (j != 0 && a[j - 1] < score) {
                    a[j] = a[j - 1];
                    --j;
                }
                a[j] = score;
            }
            if (service == 1) return abi.encode(a);
            return abi.encode(a[(n - 1) / 2] + a[n / 2]); // exact doubled median
        }
        if (service == 7) {
            if (n != 2) revert InvalidInput();
            return abi.encode((a[0] * 60 + a[1] - 1) / a[1]); // whole minutes, rounded up
        }
        if (n != 3) revert InvalidInput();
        if (service == 4) {
            return abi.encode((a[0] * a[2] * 100 + a[1] / 2) / a[1]); // hundredths of a gram
        }
        // Architect, square tiles with partial edge tiles counted in full.
        return abi.encode(((a[0] + a[2] - 1) / a[2]) * ((a[1] + a[2] - 1) / a[2]));
    }
}


/// Deterministic public work on the source chain. Holds no tokens.
/// The payment witnesses separately verify that the order is funded and that
/// every field, including the input commitment, matches the accepted order.
contract WorkDesk is GuildTools {
    IWorkKeepers public immutable world;
    mapping(bytes32 => bool) public delivered;

    error InvalidWorld();
    error InvalidOrder();
    error InvalidHolder();
    error AlreadyDelivered();

    event Delivered(
        bytes32 indexed terms, uint256 indexed id, uint256 version,
        address indexed owner, uint8 service, bytes32 inputHash,
        bytes32 outputHash, bytes output
    );

    constructor(address keeperWorld) {
        if (keeperWorld.code.length == 0) revert InvalidWorld();
        world = IWorkKeepers(keeperWorld);
    }

    function perform(bytes32 terms, uint256 id, uint256 version, uint8 service, bytes calldata input)
        external returns (bytes memory output)
    {
        if (terms == bytes32(0) || id == 0 || id > 5000 || service != (id - 1) % 8) {
            revert InvalidOrder();
        }
        if (world.ownerOf(id) != msg.sender || world.holderVersion(id) != version) {
            revert InvalidHolder();
        }
        if (input.length == 0 || input.length > 1088) revert InvalidInput();
        bytes32 inputHash = keccak256(input);
        // Another Keeper or a mistyped input cannot consume this delivery slot.
        bytes32 slot = keccak256(abi.encode(terms, id, version, inputHash));
        if (delivered[slot]) revert AlreadyDelivered();
        output = _work(service, input);
        delivered[slot] = true;
        emit Delivered(terms, id, version, msg.sender, service, inputHash, keccak256(output), output);
    }

}

