// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
// Exact stage and step functions from the historic renderer. No legacy card selector here.
contract Ages {
    function stageFor(uint256 activations) public pure returns (uint256) {
        if (activations < 1_000) return 0;
        if (activations < 10_000) return 1;
        if (activations < 100_000) return 2;
        if (activations < 1_000_000) return 3;
        if (activations < 10_000_000) return 4;
        if (activations < 100_000_000) return 5;
        if (activations < 1_000_000_000) return 6;
        return 7;
    }

    /// @notice Four milestones in each of the eight portrait ages. Zero based.
    function stepFor(uint256 n) public pure returns (uint256) {
        uint256 age = stageFor(n);
        if (age == 0) return n < 10 ? 0 : n < 100 ? 1 : n < 500 ? 2 : 3;
        uint256 units = n / (10 ** (age + 2));
        return age * 4 + (units < 2 ? 0 : units < 4 ? 1 : units < 7 ? 2 : 3);
    }

}
