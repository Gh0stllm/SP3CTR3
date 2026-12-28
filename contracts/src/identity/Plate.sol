// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
contract Plate {
    constructor(bytes memory body) {
        require(body.length > 0 && body.length <= 24575);
        bytes memory data=bytes.concat(hex"00",body);
        assembly ("memory-safe") { return(add(data,32),mload(data)) }
    }
}
